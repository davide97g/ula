extends CanvasLayer
## Radio widget (bottom-right) + karaoke lyrics (bottom-centre). Pure view over
## scripts/radio/radio_controller.gd, which it creates.
##
## Sits just above the minimap (scripts/ui/minimap.gd, group "minimap": reserved_height()).
## Off: "Accendi Radio" pill. Pairing: code + "Apri Cassette" / "Annulla". Connecting: tuning
## animation. On: artwork, title, artist, station, progress, mute, volume, Salta (for everyone),
## Spegni (for everyone); collapsible to a slim pill. Keys: N skip, B mute.
## Never takes keyboard focus (UiTheme.no_focus), swallows its own clicks, hides with the HUD
## (garage / photo mode via hud.gameplay_visibility_changed, quick photos via the
## "photo_hide" group).

const UiTheme := preload("res://scripts/ui/ui_theme.gd")
const RadioController := preload("res://scripts/radio/radio_controller.gd")
const RadioPlayer := preload("res://scripts/radio/radio_player.gd")

const CARD_W := 356.0
const MARGIN := 22.0

const ICONS := {
	"radio": '<rect x="3" y="8" width="18" height="13" rx="3"/><path d="M7 8l10-5"/><circle cx="15.5" cy="14.5" r="2.6"/><path d="M6.5 12.5h3M6.5 16.5h3"/>',
	"volume": '<path d="M11 5L6 9H3v6h3l5 4z" fill="#fff"/><path d="M15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13"/>',
	"mute": '<path d="M11 5L6 9H3v6h3l5 4z" fill="#fff"/><path d="M22 9l-6 6M16 9l6 6"/>',
	"skip": '<path d="M5 5l10 7-10 7z" fill="#fff"/><path d="M19 5v14"/>',
	"power": '<path d="M12 3v9"/><path d="M18.4 7a8 8 0 1 1-12.8 0"/>',
	"open": '<path d="M14 4h6v6M20 4l-9 9"/><path d="M18 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4"/>',
	"note": '<path d="M9 18V5l11-2v13"/><circle cx="6.5" cy="18" r="2.5" fill="#fff"/><circle cx="17.5" cy="16" r="2.5" fill="#fff"/>',
	"collapse": '<path d="M6 9l6 6 6-6"/>',
	"close": '<path d="M6 6l12 12M18 6L6 18"/>',
}

var controller: RadioController

var _net: Node
var _hud: CanvasLayer
var _root: Control
var _pill: Button
var _card: PanelContainer
var _station: Label
var _collapse_btn: Button
var _pages := {}
var _code: Label
var _pair_hint: Label
var _pair_wait: Label
var _open_btn: Button
var _loading_text: Label
var _art: TextureRect
var _art_ph: PanelContainer
var _title: Label
var _artist: Label
var _status: Label
var _status_dot: Eq
var _tap_btn: Button
var _progress: Progress
var _mute_btn: Button
var _vol: HSlider
var _skip_btn: Button
var _off_btn: Button
var _mini: Button
var _mini_eq: Eq
var _mini_label: Label
var _lyrics: Lyrics
var _collapsed := false
var _gameplay_visible := true
var _photo_hidden := false
var _icon_cache := {}
var _t := 0.0
var _lift := 0.0        ## extra bottom offset: the minimap's reserved height
var _lift_poll := 0.0


func setup(net: Node, hud: CanvasLayer) -> void:
	_net = net
	_hud = hud


func _ready() -> void:
	if _net and _net.get("mode") == 3:  # Network.Mode.SERVER: dedicated relay has no UI
		queue_free()
		return
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("photo_hide")
	controller = RadioController.new()
	controller.name = "RadioController"
	controller.setup(_net, _hud)
	add_child(controller)
	_build()
	controller.changed.connect(_refresh)
	controller.track_changed.connect(_on_track)
	controller.artwork_changed.connect(_on_artwork)
	if _hud and _hud.has_signal("gameplay_visibility_changed"):
		_hud.gameplay_visibility_changed.connect(func(v: bool) -> void:
			_gameplay_visible = v
			_apply_visibility())
	_refresh()


## Quick photo (P) hides overlays for one frame.
func set_photo_hidden(v: bool) -> void:
	_photo_hidden = v
	_apply_visibility()


func _apply_visibility() -> void:
	_root.visible = _gameplay_visible and not _photo_hidden


# --- build ----------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.name = "RadioRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.get_theme()
	add_child(_root)

	_lyrics = Lyrics.new()
	_lyrics.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lyrics.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_lyrics)

	# Off: the pill.
	_pill = _icon_button("Accendi Radio", "radio", "RadioPill", 20)
	_style_pill(_pill)
	_anchor_br(_pill)
	_pill.pressed.connect(func() -> void: controller.press_power())
	_pill.tooltip_text = "Musica da Cassette, per tutti i giocatori"
	_root.add_child(_pill)

	# Collapsed player.
	_mini = Button.new()
	_style_pill(_mini)
	_mini.custom_minimum_size = Vector2(16 + 18 + 10 + 210 + 18, 44)
	_mini.tooltip_text = "Apri la radio"
	_anchor_br(_mini)
	_mini.pressed.connect(func() -> void:
		_collapsed = false
		_refresh())
	var mh := HBoxContainer.new()
	mh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mh.set_anchors_preset(Control.PRESET_FULL_RECT)
	mh.offset_left = 16
	mh.offset_right = -18
	mh.add_theme_constant_override("separation", 10)
	_mini.add_child(mh)
	_mini_eq = Eq.new()
	_mini_eq.custom_minimum_size = Vector2(18, 18)
	_mini_eq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mh.add_child(_mini_eq)
	_mini_label = UiTheme.label("", "", 16)
	_mini_label.add_theme_font_override("font", UiTheme.font("Nunito", 800))
	_mini_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mini_label.custom_minimum_size.x = 210
	_mini_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mini_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mh.add_child(_mini_label)
	_root.add_child(_mini)

	# The card.
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := UiTheme.panel_box()
	sb.set_content_margin_all(16)
	sb.content_margin_top = 12
	_card.add_theme_stylebox_override("panel", sb)
	_card.custom_minimum_size.x = CARD_W
	_anchor_br(_card)
	_root.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_card.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 7)
	v.add_child(head)
	var ri := TextureRect.new()
	ri.texture = _icon("radio")
	ri.custom_minimum_size = Vector2(17, 17)
	ri.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ri.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ri.modulate = UiTheme.TERRACOTTA
	ri.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(ri)
	_station = UiTheme.label("RADIO", "Section", 13)
	_station.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_station.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_station.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_station)
	_collapse_btn = _small_icon_button("collapse", "Riduci")
	_collapse_btn.pressed.connect(func() -> void:
		_collapsed = true
		_refresh())
	head.add_child(_collapse_btn)

	_pages.pairing = _build_pairing()
	_pages.loading = _build_loading()
	_pages.player = _build_player()
	for k: String in _pages:
		v.add_child(_pages[k])

	UiTheme.no_focus(_root)


func _build_pairing() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pair_hint = UiTheme.label("Apri Cassette e autorizza Ciamioncino, poi scegli le playlist.", "", 15)
	_pair_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pair_hint.custom_minimum_size.x = CARD_W - 32
	v.add_child(_pair_hint)
	var code_box := PanelContainer.new()
	code_box.theme_type_variation = "Card"
	v.add_child(code_box)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 0)
	code_box.add_child(cv)
	var cl := UiTheme.label("CODICE", "Muted", 12)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(cl)
	_code = UiTheme.label("····-····", "Title", 32)
	_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var fv := FontVariation.new()
	fv.base_font = UiTheme.title_font()
	fv.spacing_glyph = 3
	_code.add_theme_font_override("font", fv)
	cv.add_child(_code)
	_pair_wait = UiTheme.label("In attesa dell'autorizzazione", "Muted", 14)
	_pair_wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_pair_wait)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_open_btn = _icon_button("Apri Cassette", "open", "Primary", 18)
	_open_btn.add_theme_font_size_override("font_size", 17)
	_open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_open_btn.pressed.connect(func() -> void: controller.reopen_cassette())
	row.add_child(_open_btn)
	var cancel := Button.new()
	cancel.text = "Annulla"
	cancel.theme_type_variation = "Ghost"
	cancel.custom_minimum_size.y = 40
	cancel.pressed.connect(func() -> void: controller.cancel_pairing())
	row.add_child(cancel)
	return v


func _build_loading() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.custom_minimum_size.y = 64
	var eq := Eq.new()
	eq.custom_minimum_size = Vector2(30, 30)
	eq.bars = 4
	eq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(eq)
	var lv := VBoxContainer.new()
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lv.add_theme_constant_override("separation", 0)
	h.add_child(lv)
	_loading_text = UiTheme.label("Sintonizzo la radio…", "Big", 20)
	lv.add_child(_loading_text)
	lv.add_child(UiTheme.label("Chiedo la playlist a Cassette", "Muted", 14))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	var stop := _small_icon_button("close", "Annulla")
	stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stop.pressed.connect(func() -> void: controller.turn_off())
	h.add_child(stop)
	return h


func _build_player() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	v.add_child(top)

	var art_frame := Control.new()
	art_frame.custom_minimum_size = Vector2(84, 84)
	top.add_child(art_frame)
	_art_ph = PanelContainer.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.CREAM_DEEP, 13, 0, UiTheme.BORDER, 0.0))
	art_frame.add_child(_art_ph)
	var note := TextureRect.new()
	note.texture = _icon("note")
	note.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	note.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	note.custom_minimum_size = Vector2(34, 34)
	note.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.modulate = Color(UiTheme.INK_SOFT, 0.6)
	_art_ph.add_child(note)
	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art_frame.add_child(_art)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 1)
	top.add_child(info)
	_title = UiTheme.label("", "Big", 20)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.custom_minimum_size.x = 120
	info.add_child(_title)
	_artist = UiTheme.label("", "Muted", 15)
	_artist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_artist.custom_minimum_size.x = 120
	info.add_child(_artist)
	var sr := HBoxContainer.new()
	sr.add_theme_constant_override("separation", 6)
	info.add_child(sr)
	_status_dot = Eq.new()
	_status_dot.custom_minimum_size = Vector2(13, 13)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.color = UiTheme.SAGE
	sr.add_child(_status_dot)
	_status = UiTheme.label("", "", 13)
	_status.add_theme_font_override("font", UiTheme.font("Nunito", 800))
	_status.add_theme_color_override("font_color", UiTheme.SAGE)
	sr.add_child(_status)

	_tap_btn = Button.new()
	_tap_btn.text = "Tocca per ascoltare"
	_tap_btn.theme_type_variation = "Primary"
	_tap_btn.add_theme_font_size_override("font_size", 18)
	_tap_btn.custom_minimum_size.y = 40
	_tap_btn.tooltip_text = "Il browser aspetta un tuo clic prima di far partire l'audio"
	v.add_child(_tap_btn)  # the JS gesture listener does the actual unlock

	_progress = Progress.new()
	_progress.custom_minimum_size = Vector2(0, 30)
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_progress)

	var ctl := HBoxContainer.new()
	ctl.add_theme_constant_override("separation", 6)
	v.add_child(ctl)
	_mute_btn = _small_icon_button("volume", "Muto (B)")
	_mute_btn.pressed.connect(func() -> void: controller.toggle_mute())
	ctl.add_child(_mute_btn)
	_vol = HSlider.new()
	_vol.min_value = 0.0
	_vol.max_value = 1.0
	_vol.step = 0.01
	_vol.custom_minimum_size = Vector2(96, 30)
	_vol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_vol.tooltip_text = "Volume (solo per te)"
	_vol.value_changed.connect(func(x: float) -> void: controller.set_volume(x))
	ctl.add_child(_vol)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctl.add_child(spacer)
	_skip_btn = _icon_button("Salta", "skip", "Button", 16)
	_skip_btn.add_theme_font_size_override("font_size", 16)
	_skip_btn.tooltip_text = "Salta il brano per tutti (N)"
	_skip_btn.custom_minimum_size.y = 36
	_skip_btn.pressed.connect(func() -> void: controller.skip())
	ctl.add_child(_skip_btn)
	_off_btn = _small_icon_button("power", "Spegni la radio per tutti")
	_off_btn.pressed.connect(func() -> void: controller.turn_off())
	ctl.add_child(_off_btn)
	return v


# --- widgets helpers ------------------------------------------------------------

func _anchor_br(c: Control) -> void:
	c.anchor_left = 1.0
	c.anchor_right = 1.0
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_right = -MARGIN
	c.offset_bottom = -MARGIN - _lift
	c.offset_left = -MARGIN
	c.offset_top = -MARGIN - _lift
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _style_pill(b: Button) -> void:
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s := UiTheme.box(Color(UiTheme.CREAM, 0.96) if st == "normal" else (Color("#fffaf0") if st == "hover" else UiTheme.CREAM_DARK), 24, 2, UiTheme.BORDER, 0.0)
		s.content_margin_left = 16
		s.content_margin_right = 20
		s.content_margin_top = 9
		s.content_margin_bottom = 10
		s.shadow_color = Color(UiTheme.SHADOW, 0.22)
		s.shadow_size = 10
		s.shadow_offset = Vector2(0, 4)
		b.add_theme_stylebox_override(st, s)
	b.add_theme_font_override("font", UiTheme.font("Nunito", 800))
	b.add_theme_font_size_override("font_size", 17)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, UiTheme.INK)
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, UiTheme.TERRACOTTA)
	b.add_theme_constant_override("h_separation", 9)


func _icon_button(text: String, icon: String, variation: String, icon_px: int) -> Button:
	var b := Button.new()
	b.text = text
	if variation != "RadioPill":
		b.theme_type_variation = variation
	b.icon = _icon(icon)
	var ic := Color("#fff6e8") if variation == "Primary" else UiTheme.TERRACOTTA
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, ic)
	b.add_theme_color_override("icon_disabled_color", Color(ic, 0.4))
	b.add_theme_constant_override("icon_max_width", icon_px)
	b.add_theme_constant_override("h_separation", 7)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


func _small_icon_button(icon: String, tip: String) -> Button:
	var b := Button.new()
	b.icon = _icon(icon)
	b.tooltip_text = tip
	b.theme_type_variation = "Ghost"
	b.add_theme_constant_override("icon_max_width", 18)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(36, 36)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var s := UiTheme.box(Color(0, 0, 0, 0) if st == "normal" else (Color(UiTheme.CREAM_DARK, 0.9) if st == "hover" else UiTheme.CREAM_DEEP), 18, 0, UiTheme.BORDER, 0.0)
		s.set_content_margin_all(8)
		b.add_theme_stylebox_override(st, s)
	for c in ["icon_normal_color", "icon_focus_color"]:
		b.add_theme_color_override(c, UiTheme.INK_SOFT)
	for c in ["icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(c, UiTheme.TERRACOTTA)
	return b


func _icon(key: String) -> Texture2D:
	if _icon_cache.has(key):
		return _icon_cache[key]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % ICONS[key]
	var img := Image.new()
	var tex: Texture2D = null
	if img.load_svg_from_string(svg, 3.0) == OK:
		tex = ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex


# --- state -> view --------------------------------------------------------------

func _refresh() -> void:
	if controller == null:
		return
	var P := RadioController.Phase
	var ph := controller.phase
	_pill.visible = ph == P.OFF
	_card.visible = ph != P.OFF and not (ph == P.ON and _collapsed)
	_mini.visible = ph == P.ON and _collapsed
	_collapse_btn.visible = ph == P.ON
	_pages.pairing.visible = ph == P.PAIRING
	_pages.loading.visible = ph == P.CONNECTING
	_pages.player.visible = ph == P.ON
	var st := controller.state
	var sname := str(st.get("stationName", ""))
	_station.text = (sname if sname != "" else "Radio").to_upper()
	if ph == P.PAIRING:
		_station.text = "COLLEGA LA RADIO"
		_code.text = controller.pair_code if controller.pair_code != "" else "····-····"
		_open_btn.disabled = controller.approve_url.is_empty()
		_open_btn.text = "Riapri Cassette" if controller.pair_popup_opened else "Apri Cassette"
	if ph != P.ON:
		_collapsed = _collapsed and ph != P.OFF
	var tr := controller.track()
	_title.text = str(tr.get("title", ""))
	_artist.text = str(tr.get("artist", ""))
	_mini_label.text = "%s · %s" % [tr.get("title", ""), tr.get("artist", "")] if not tr.is_empty() else "Radio"
	_vol.set_value_no_signal(controller.volume)
	_sync_mute_icon()
	# Zero-size rects growing up-left: each one snaps to its minimum size when pages change.
	for c: Control in [_card, _pill, _mini]:
		_anchor_br(c)


func _sync_mute_icon() -> void:
	var off := controller.muted or controller.volume <= 0.001
	_mute_btn.icon = _icon("mute" if off else "volume")
	_mute_btn.tooltip_text = "Riattiva audio (B)" if off else "Muto (B)"


func _on_track(_t: Dictionary) -> void:
	_lyrics.set_lines(controller.synced_lyrics())
	_refresh()


func _on_artwork(tex: Texture2D) -> void:
	_art.texture = tex
	_art_ph.visible = tex == null


func _process(delta: float) -> void:
	if controller == null:
		return
	_t += delta
	_lift_poll -= delta
	if _lift_poll <= 0.0:
		_lift_poll = 0.2
		var mm := get_tree().get_first_node_in_group("minimap")
		var lift := float(mm.call("reserved_height")) if mm and mm.has_method("reserved_height") else 0.0
		var hud := get_tree().get_first_node_in_group("game_hud")  # arena: dials bottom-right
		if hud and hud.has_method("reserved_height"):
			lift = maxf(lift, float(hud.call("reserved_height")))
		if lift != _lift:
			_lift = lift
			for c: Control in [_card, _pill, _mini]:
				_anchor_br(c)
	var ph := controller.phase
	if ph == RadioController.Phase.PAIRING:
		var dots := int(_t * 2.0) % 4
		_pair_wait.text = ("Creo il codice" if controller.pair_code.is_empty() else "In attesa dell'autorizzazione") + ".".repeat(dots)
	var p := controller.player
	if ph == RadioController.Phase.ON:
		var dur := p.duration()
		_progress.value = p.position
		_progress.total = dur
		var S := RadioPlayer.Status
		var text := ""
		var col := UiTheme.SAGE
		var anim := false
		match p.status:
			S.PLAYING:
				text = "IN ONDA"
				anim = true
				if controller.muted or controller.volume <= 0.001:
					text = "IN ONDA · MUTO"
			S.BUFFERING:
				text = "Buffering…"
				col = UiTheme.INK_SOFT
			S.LOADING, S.STARTING:
				text = "Carico il brano…"
				col = UiTheme.INK_SOFT
			S.ENDED:
				text = "Prossimo brano…"
				col = UiTheme.INK_SOFT
			S.BLOCKED:
				text = "Audio in pausa dal browser"
				col = UiTheme.TERRACOTTA
			S.ERROR:
				text = "Audio non disponibile, riprovo…"
				col = UiTheme.TERRACOTTA
			S.UNSUPPORTED:
				text = "Installa ffmpeg per sentire la radio" if not OS.has_feature("web") else "L'audio suona nella versione browser"
				col = UiTheme.INK_SOFT
				anim = true
		if controller.state.get("loading", false):
			text = "Prossimo brano…"
			col = UiTheme.INK_SOFT
			anim = false
		_status.text = text
		_status.add_theme_color_override("font_color", col)
		_status_dot.color = col
		_status_dot.playing = anim
		_mini_eq.playing = anim
		_tap_btn.visible = p.status == S.BLOCKED
		if _tap_btn.visible != _tap_was_visible:
			_tap_was_visible = _tap_btn.visible
			_refresh()
		_skip_btn.disabled = controller.state.get("loading", false)
	var show_lyrics := ph == RadioController.Phase.ON and p.status in [
		RadioPlayer.Status.PLAYING, RadioPlayer.Status.BUFFERING, RadioPlayer.Status.UNSUPPORTED, RadioPlayer.Status.BLOCKED]
	_lyrics.tick(p.position * 1000.0, delta, show_lyrics)


var _tap_was_visible := false


func _unhandled_input(event: InputEvent) -> void:
	if controller == null or controller.phase != RadioController.Phase.ON:
		return
	if get_tree().get_meta("ui_modal", "") != "":
		return
	if event.is_action_pressed("radio_skip"):
		controller.skip()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("radio_mute"):
		controller.toggle_mute()
		_sync_mute_icon()
		get_viewport().set_input_as_handled()


# --- drawn widgets ----------------------------------------------------------------

## Little equalizer: animated bars when playing, a calm dot row otherwise.
class Eq extends Control:
	var bars := 3
	var playing := true
	var color := UiTheme.TERRACOTTA
	var _t := 0.0

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var w := size.x / (bars * 1.6 - 0.6)
		for i in bars:
			var k := 0.35
			if playing:
				k = 0.3 + 0.7 * absf(sin(_t * (3.1 + i * 1.7) + i * 1.3))
			var h := maxf(size.y * k, w)
			var x := i * w * 1.6
			draw_rect(Rect2(x, size.y - h, w, h), color, true)
			draw_circle(Vector2(x + w * 0.5, size.y - h), w * 0.5, color, true, -1.0, true)


## Thin progress bar with elapsed / total time.
class Progress extends Control:
	var value := 0.0
	var total := 0.0

	func _process(_delta: float) -> void:
		if is_visible_in_tree():
			queue_redraw()

	func _draw() -> void:
		var y := 6.0
		var h := 6.0
		draw_rect(Rect2(0, y, size.x, h), UiTheme.CREAM_DEEP, true)
		draw_circle(Vector2(0, y + h * 0.5), h * 0.5, UiTheme.CREAM_DEEP, true, -1.0, true)
		draw_circle(Vector2(size.x, y + h * 0.5), h * 0.5, UiTheme.CREAM_DEEP, true, -1.0, true)
		var f := clampf(value / total, 0.0, 1.0) if total > 0.0 else 0.0
		var fx := size.x * f
		draw_circle(Vector2(0, y + h * 0.5), h * 0.5, UiTheme.TERRACOTTA, true, -1.0, true)
		if fx > 0.0:
			draw_rect(Rect2(0, y, fx, h), UiTheme.TERRACOTTA, true)
			draw_circle(Vector2(fx, y + h * 0.5), h * 0.5 + 1.5, UiTheme.TERRACOTTA, true, -1.0, true)
		var font := UiTheme.font("Nunito", 800)
		var a := _fmt(value)
		var b := _fmt(total)
		draw_string(font, Vector2(0, 28), a, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.INK_SOFT)
		var bw := font.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, Vector2(size.x - bw, 28), b, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.INK_SOFT)

	static func _fmt(s: float) -> String:
		var t := maxi(int(s), 0)
		return "%d:%02d" % [t / 60, t % 60]


## Karaoke lyrics: current line big and bright, next line smaller and dim; on each change the
## old line drifts up and fades, the next one grows into place.
class Lyrics extends Control:
	const LEAD_MS := 120.0
	const ANIM := 0.42
	const SHOW_AHEAD_MS := 4000.0
	var lines: Array = []
	var idx := -1
	var prev := -1
	var anim := 1.0
	var fade := 0.0

	func set_lines(l: Array) -> void:
		lines = l
		idx = -1
		prev = -1
		anim = 1.0

	func tick(pos_ms: float, delta: float, show: bool) -> void:
		var n := -1
		for i in lines.size():
			if float(lines[i].timeMs) <= pos_ms + LEAD_MS:
				n = i
			else:
				break
		if n != idx:
			prev = idx if n == idx + 1 else -1
			idx = n
			anim = 0.0
		anim = minf(anim + delta / ANIM, 1.0)
		var soon := idx >= 0 or (lines.size() > 0 and float(lines[0].timeMs) - pos_ms < SHOW_AHEAD_MS)
		var want := 1.0 if show and not lines.is_empty() and soon else 0.0
		fade = move_toward(fade, want, delta / 0.5)
		if fade > 0.0 or want > 0.0:
			queue_redraw()

	func _text(i: int) -> String:
		if i < 0 or i >= lines.size():
			return ""
		var t := str(lines[i].text).strip_edges()
		return t if t != "" else "♪"

	func _draw() -> void:
		if fade <= 0.001:
			return
		var w := size.x
		var cx := w * 0.5
		var max_w := minf(w - 2.0 * maxf(250.0, w * 0.5 - 430.0), 860.0)
		max_w = maxf(max_w, 240.0)
		var cur_y := size.y - 104.0
		var next_y := size.y - 62.0
		var e := 1.0 - pow(1.0 - anim, 3.0)
		var big := UiTheme.title_font()
		var small := UiTheme.font("Nunito", 800)
		if prev >= 0 and anim < 1.0:
			_line(big, _text(prev), cx, cur_y - 34.0 * e, 34, max_w, (1.0 - e) * fade, true)
		if idx >= 0:
			var sz := int(lerpf(23.0, 34.0, e))
			var y := lerpf(next_y, cur_y, e) if prev >= 0 or anim < 1.0 else cur_y
			_line(big if e > 0.5 else small, _text(idx), cx, y, sz, max_w, lerpf(0.6, 1.0, e) * fade, true)
		var nxt := idx + 1
		if nxt < lines.size():
			_line(small, _text(nxt), cx, next_y + 10.0 * (1.0 - e), 23, max_w, 0.6 * e * fade, false)

	func _line(font: Font, text: String, cx: float, y: float, sz: int, max_w: float, alpha: float, current: bool) -> void:
		if text.is_empty() or alpha <= 0.01:
			return
		if text == "♪" and not font.has_char(0x266A):
			text = "· · ·"
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		while tw > max_w and sz > 15:
			sz -= 1
			tw = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		var p := Vector2(cx - minf(tw, max_w) * 0.5, y)
		var ink := Color(0.16, 0.09, 0.05)
		# Soft halo, then a crisp outline, then the fill: readable on sky, grass and snow-bright dust.
		draw_string_outline(font, p + Vector2(0, 3), text, HORIZONTAL_ALIGNMENT_LEFT, max_w, sz, 18, Color(ink, 0.10 * alpha))
		draw_string_outline(font, p + Vector2(0, 2), text, HORIZONTAL_ALIGNMENT_LEFT, max_w, sz, 11, Color(ink, 0.22 * alpha))
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, max_w, sz, 6, Color(UiTheme.INK, 0.85 * alpha))
		var fill := Color("#fff6e3") if current else Color("#f3e3c4")
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, max_w, sz, Color(fill, alpha))
