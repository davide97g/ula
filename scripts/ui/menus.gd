extends CanvasLayer
## Front end over the garage studio: title, main menu, career board, garage tuning,
## car dealer, options, results. Keyboard/gamepad navigable (focus), mouse works too.
## Emits start_event(ev) for main.gd; the garage scene shows live previews.

const UiTheme := preload("res://scripts/ui/ui_theme.gd")
const CarStats := preload("res://scripts/car/car_stats.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Tracks := preload("res://scripts/track/tracks.gd")

signal start_event(ev: Dictionary)
signal quit_game

var garage: Node3D              ## garage_scene.gd
var _root: Control
var _page: Control
var _money: Label
var _title_t := 0.0
var _cfg := {}                  ## working copy of the car being tuned
var _stats_box: VBoxContainer
var _list: VBoxContainer
var _detail: Label
var _cat := ""
var _back_target := ""
var _opt := {"laps": 0, "ai": 3, "diff": 1}   ## quick race options (laps 0 = track default)
const DIFFS := [["FACILE", 0.8], ["NORMALE", 0.9], ["DIFFICILE", 0.98], ["LEGGENDA", 1.05]]


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_money = _label("", UiTheme.num_font(), 30, UiTheme.LIME)
	_money.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money.position = Vector2(-460, 40)
	_money.size = Vector2(420, 40)
	_root.add_child(_money)
	_money.visible = false   # no career, no money


func _refresh_money() -> void:
	_money.text = UiTheme.money(Game.money)


func _label(text: String, f: Font, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _clear() -> void:
	if _page:
		_page.queue_free()
	_page = Control.new()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_page)
	_page.modulate.a = 0.0
	create_tween().tween_property(_page, "modulate:a", 1.0, 0.2)


func _header(title: String, sub := "") -> void:
	var t := _label(title, UiTheme.title_font(), 44, UiTheme.WHITE)
	t.position = Vector2(70, 46)
	_page.add_child(t)
	var bar := ColorRect.new()
	bar.color = UiTheme.LIME
	bar.position = Vector2(70, 110)
	bar.size = Vector2(140, 5)
	_page.add_child(bar)
	if sub != "":
		var s := _label(sub, UiTheme.body_font(), 24, UiTheme.CYAN)
		s.position = Vector2(226, 96)
		_page.add_child(s)


func _hint(text: String) -> void:
	var h := _label(text, UiTheme.body_font(), 20, UiTheme.DIM)
	h.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	h.position = Vector2(70, -60)
	_page.add_child(h)


func _button(parent: Control, text: String, cb: Callable, sub := "", disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(440, 56)
	b.disabled = disabled
	if sub != "":
		b.tooltip_text = sub
	b.pressed.connect(func() -> void:
		Sfx.ui("select")
		cb.call())
	b.focus_entered.connect(func() -> void: Sfx.ui("move", -6.0))
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	parent.add_child(b)
	return b


func _column(pos: Vector2, sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.position = pos
	v.add_theme_constant_override("separation", sep)
	_page.add_child(v)
	return v


func _focus_first(c: Control) -> void:
	for n in c.find_children("*", "BaseButton", true, false):
		if not (n as BaseButton).disabled:
			(n as Control).grab_focus.call_deferred()
			return


# --------------------------------------------------------------------------------------
# Title
# --------------------------------------------------------------------------------------

func show_title() -> void:
	_clear()
	_money.visible = false
	garage.focus("hero")
	var logo := _label("VICENZA", UiTheme.title_font(), 132, UiTheme.WHITE)
	logo.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	logo.position = Vector2(90, -270)
	logo.add_theme_constant_override("outline_size", 14)
	logo.add_theme_color_override("font_outline_color", Color(UiTheme.CYAN, 0.35))
	_page.add_child(logo)
	var under := _label("UNDERGROUND", UiTheme.heavy_font(), 64, UiTheme.LIME)
	under.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	under.position = Vector2(98, -120)
	_page.add_child(under)
	var stripe := ColorRect.new()
	stripe.color = UiTheme.LIME
	stripe.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	stripe.position = Vector2(96, -132)
	stripe.size = Vector2(560, 6)
	_page.add_child(stripe)
	var sub := _label("Montecchio · Altavilla · Creazzo · Vicenza", UiTheme.font("Saira", 700, true), 30, UiTheme.MAGENTA)
	sub.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	sub.position = Vector2(100, -40)
	_page.add_child(sub)
	var press := _label("PREMI INVIO", UiTheme.heavy_font(), 36, UiTheme.LIME)
	press.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	press.position = Vector2(-140, -170)
	_page.add_child(press)
	var tw := press.create_tween().set_loops()   # bound to the label: dies with the page
	tw.tween_property(press, "modulate:a", 0.25, 0.6)
	tw.tween_property(press, "modulate:a", 1.0, 0.6)
	_back_target = "title"


# --------------------------------------------------------------------------------------
# Main menu
# --------------------------------------------------------------------------------------

func show_main() -> void:
	_clear()
	_money.visible = false
	_back_target = "main_root"   # ESC from the menu goes back to the title
	garage.focus("default")
	garage.show_car(Game.car_config())
	_header("MENU", "Montecchio Maggiore — Vicenza · strade vere")
	var col := _column(Vector2(70, 200))
	_button(col, "GARA SINGOLA", show_modes)
	_button(col, "SCEGLI AUTO", show_dealer)
	_button(col, "GARAGE", show_garage)
	_button(col, "OPZIONI", show_options)
	_button(col, "ESCI", func() -> void: quit_game.emit())
	_car_card()
	_hint("↑↓ scegli · INVIO conferma · ESC indietro · trascina per ruotare l'auto")
	_focus_first(col)


func _car_card() -> void:
	var cfg := Game.car_config()
	var base: Dictionary = CarStats.CARS[cfg["car"]]
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	card.position = Vector2(-560, -330)
	card.custom_minimum_size = Vector2(500, 0)
	_page.add_child(card)
	var v := VBoxContainer.new()
	card.add_child(v)
	v.add_child(_label(base["name"], UiTheme.title_font(), 30, UiTheme.WHITE))
	v.add_child(_label("%s  ·  %s" % [base["tag"], CarStats.CLASSES.get(base.get("class", ""), "")], UiTheme.body_font(), 22, UiTheme.CYAN))
	_ability_into(v, base)
	_stats_into(v, cfg)


func _stats_into(v: VBoxContainer, cfg: Dictionary, compare := {}) -> void:
	var r := CarStats.ratings(cfg)
	var rc := CarStats.ratings(compare) if not compare.is_empty() else {}
	for k in r:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var l := _label(k.to_upper(), UiTheme.font("Saira", 700, true, 80), 18, UiTheme.DIM)
		l.custom_minimum_size = Vector2(150, 0)
		row.add_child(l)
		var bars := HBoxContainer.new()
		bars.add_theme_constant_override("separation", 3)
		var val: float = r[k]
		var old: float = rc.get(k, val)
		for i in 10:
			var seg := ColorRect.new()
			seg.custom_minimum_size = Vector2(26, 14)
			var lit := i < roundi(val)
			var was := i < roundi(old)
			seg.color = UiTheme.LIME if lit and was else (UiTheme.CYAN if lit else (UiTheme.RED if was else Color(1, 1, 1, 0.08)))
			bars.add_child(seg)
		row.add_child(bars)
		v.add_child(row)


# --------------------------------------------------------------------------------------
# Career
# --------------------------------------------------------------------------------------

func show_career() -> void:
	_clear()
	_back_target = "main"
	garage.focus("side")
	_header("CARRIERA", "Vinci per sbloccare le prossime gare")
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(70, 190)
	scroll.size = Vector2(800, get_viewport().get_visible_rect().size.y - 290)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_page.add_child(scroll)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)
	const TYPES := {"circuit": "CIRCUITO", "sprint": "SPRINT", "drift": "DRIFT", "time": "CRONOMETRO"}
	for ev in Game.EVENTS:
		var unlocked := Game.event_unlocked(ev)
		var won: bool = int(Game.wins.get(ev["id"], 0)) == 1
		var mark := "✔ " if won else ("  " if unlocked else "🔒 ")
		var tname: String = Tracks.TRACKS.get(str(ev.get("track", "shinkai")), Tracks.SHINKAI_LOOP)["name"]
		var txt := "%s%s   ·  %s  ·  %s  ·  %s" % [mark, ev["name"], TYPES[ev["type"]], tname, UiTheme.money(int(ev["reward"]))]
		var b := _button(col, txt, func() -> void: start_event.emit(ev), "", not unlocked)
		b.custom_minimum_size = Vector2(760, 54)
		if won:
			b.add_theme_color_override("font_color", UiTheme.LIME)
	_hint("Vittorie: %d / %d · ESC indietro" % [Game.events_won(), Game.EVENTS.size()])
	_focus_first(col)


# --------------------------------------------------------------------------------------
# Track picker (quick race / free drift)
# --------------------------------------------------------------------------------------

## Draws a track outline from its control points (same spline handles as the builder).
class TrackMap extends Control:
	var pts: PackedVector2Array = []
	var accent := Color.WHITE
	var closed := true

	## Real route (data/map/routes.json "pts": x, z metres).
	func set_route(r: Dictionary) -> void:
		pts = PackedVector2Array()
		var raw: Array = r.pts
		var step := maxi(1, raw.size() / 400)
		for i in range(0, raw.size(), step):
			pts.append(Vector2(raw[i][0], raw[i][1]))
		pts.append(Vector2(raw[raw.size() - 1][0], raw[raw.size() - 1][1]))
		closed = bool(r.get("closed", false))
		queue_redraw()

	func set_layout(lay: Dictionary) -> void:
		var cp: Array = lay["points"]
		var n := cp.size()
		var c := Curve2D.new()
		for i in n + 1:
			var p := Vector2(cp[i % n][0], cp[i % n][2])
			var pv := Vector2(cp[(i - 1 + n) % n][0], cp[(i - 1 + n) % n][2])
			var nx := Vector2(cp[(i + 1) % n][0], cp[(i + 1) % n][2])
			var t := (nx - pv).normalized()
			c.add_point(p, -t * p.distance_to(pv) * 0.36, t * p.distance_to(nx) * 0.36)
		pts = c.tessellate(5, 3.0)
		queue_redraw()

	func _draw() -> void:
		if pts.size() < 2:
			return
		var r := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			r = r.expand(p)
		var k := minf((size.x - 40.0) / maxf(r.size.x, 1.0), (size.y - 40.0) / maxf(r.size.y, 1.0))
		var off := size * 0.5 - r.get_center() * k
		var q := PackedVector2Array()
		for p in pts:
			q.append(p * k + off)
		draw_polyline(q, Color(accent, 0.18), 16.0, true)
		draw_polyline(q, Color(accent, 0.45), 8.0, true)
		draw_polyline(q, Color(1, 1, 1, 0.95), 2.5, true)
		draw_circle(q[0], 9.0, Color("#c8ff1a"))
		if not closed:
			var e := q[q.size() - 1]
			draw_rect(Rect2(e - Vector2(9, 9), Vector2(18, 18)), Color.WHITE)
			draw_rect(Rect2(e - Vector2(9, 9), Vector2(9, 9)), Color.BLACK)
			draw_rect(Rect2(e, Vector2(9, 9)), Color.BLACK)
		var dir := (q[mini(3, q.size() - 1)] - q[0]).normalized()
		draw_line(q[0], q[0] + dir * 30.0, Color("#c8ff1a"), 4.0, true)


const Events := preload("res://scripts/race/events.gd")
const MODES := [
	["sprint", "SPRINT", "Da un paese all'altro, contro tre avversari."],
	["circuit", "CIRCUITO", "Giri su un anello di strade vere."],
	["drag", "DRAG", "800 metri dritti, cambio manuale: ogni cambiata conta."],
	["drift", "DRIFT", "Punti per stile: angolo, velocità, catene di traversi."],
]
var _ropt := {"time": 2, "wet": 0, "ai": 3, "laps": 2, "diff": 1}
var _last_kind := "sprint"


func show_modes() -> void:
	_clear()
	_back_target = "main"
	garage.focus("hero")
	_header("GARA SINGOLA", "Scegli il tipo di gara")
	var col := _column(Vector2(70, 200), 12)
	for m: Array in MODES:
		var b := _button(col, m[1], show_routes.bind(m[0]), m[2])
		b.custom_minimum_size = Vector2(620, 74)
	_hint("↑↓ scegli · INVIO conferma · ESC indietro")
	_focus_first(col)


func show_routes(kind: String) -> void:
	_clear()
	_last_kind = kind
	_back_target = "modes"
	garage.focus("hero")
	var mname := ""
	for m: Array in MODES:
		if m[0] == kind:
			mname = m[1]
	_header(mname, "Scegli il percorso")
	var col := _column(Vector2(70, 190), 10)
	var accent := UiTheme.MAGENTA if kind == "drift" else (UiTheme.LIME if kind == "drag" else UiTheme.CYAN)
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	card.position = Vector2(-700, 160)
	card.custom_minimum_size = Vector2(620, 0)
	card.add_theme_stylebox_override("panel", UiTheme.panel_box(accent))
	_page.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var tname := _label("", UiTheme.title_font(), 32, UiTheme.WHITE)
	v.add_child(tname)
	var tdist := _label("", UiTheme.body_font(), 22, accent)
	v.add_child(tdist)
	var map := TrackMap.new()
	map.custom_minimum_size = Vector2(580, 400)
	map.accent = accent
	v.add_child(map)
	var tdesc := _label("", UiTheme.body_font(), 22, UiTheme.WHITE)
	tdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tdesc.custom_minimum_size = Vector2(580, 0)
	v.add_child(tdesc)
	var trec := _label("", UiTheme.num_font(), 24, UiTheme.LIME)
	v.add_child(trec)
	var make_ev := func(id: String) -> Dictionary:
		return Events.quick(id, Events.TIMES[int(_ropt.time)], int(_ropt.wet) == 1,
			{"ai": int(_ropt.ai), "laps": int(_ropt.laps), "skill": float(DIFFS[int(_ropt.diff)][1])})
	var ids: Array = Events.ids().filter(func(id: String) -> bool: return Events.routes()[id].kind == kind)
	var shown := [ids[0]]
	var refresh := func() -> void:
		var id: String = shown[0]
		var r: Dictionary = Events.routes()[id]
		var ev: Dictionary = make_ev.call(id)
		tname.text = str(r.name)
		var km := "%.1f km" % (float(r.length) / 1000.0) if float(r.length) >= 1000.0 else "%d m" % int(r.length)
		var laps := "  ·  %d giri" % int(ev.laps) if bool(r.get("closed", false)) else ""
		tdist.text = "%s  ·  %s%s" % [str(r.get("town", "")), km, laps]
		tdesc.text = str(r.get("desc", ""))
		var rec: Dictionary = Game.records.get(id, {})
		var parts := []
		if float(rec.get("lap", 0.0)) > 0.0:
			parts.append(("Record  %s" if kind != "circuit" else "Record giro  %s") % preload("res://scripts/ui/hud.gd").fmt_time(float(rec["lap"])))
		if int(rec.get("drift", 0)) > 0:
			parts.append("Record drift  %s" % UiTheme.money(int(rec["drift"])).substr(2))
		trec.text = "  ·  ".join(parts) if not parts.is_empty() else "Nessun record: segna il primo"
		map.set_route(r)
	for id: String in ids:
		var r: Dictionary = Events.routes()[id]
		var b := _button(col, str(r.name).to_upper(), func() -> void: start_event.emit(make_ev.call(id)), str(r.get("town", "")))
		b.focus_entered.connect(func() -> void:
			shown[0] = id
			refresh.call())
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	col.add_child(spacer)
	var opts := [["time", "ORA", [0, 1, 2]], ["wet", "PIOGGIA", [0, 1]]]
	if kind in ["sprint", "circuit"]:
		opts.append(["ai", "AVVERSARI", [0, 1, 2, 3, 4, 5]])
	if kind in ["circuit", "drift"]:
		opts.append(["laps", "GIRI", [1, 2, 3, 5]])
	if kind != "drift":
		opts.append(["diff", "DIFFICOLTÀ", [0, 1, 2, 3]])
	for o: Array in opts:
		var key: String = o[0]
		var vals: Array = o[2]
		var ob := _button(col, "", func() -> void: pass)
		ob.custom_minimum_size = Vector2(440, 46)
		var label_of := func() -> String:
			var val: int = _ropt[key]
			var txt := str(val)
			match key:
				"time":
					txt = str(Events.TIME_NAMES[Events.TIMES[val]]).to_upper()
				"wet":
					txt = "SÌ" if val == 1 else "NO"
				"diff":
					txt = DIFFS[val][0]
				"ai":
					txt = "NESSUNO (CRONO)" if val == 0 else str(val)
			return "%s   ◀ %s ▶" % [o[1], txt]
		ob.text = label_of.call()
		var step := func(dir: int) -> void:
			var i := vals.find(int(_ropt[key]))
			_ropt[key] = vals[(i + dir + vals.size()) % vals.size()]
			ob.text = label_of.call()
			Sfx.ui("move", -6.0)
			refresh.call()
		ob.pressed.connect(step.bind(1))
		ob.gui_input.connect(func(e: InputEvent) -> void:
			if e.is_action_pressed("ui_left"):
				step.call(-1)
				ob.accept_event()
			elif e.is_action_pressed("ui_right"):
				step.call(1)
				ob.accept_event())
	refresh.call()
	_hint("↑↓ scegli · INVIO parti · opzioni: ← → · ESC indietro")
	_focus_first(col)


func show_tracks(mode: String) -> void:
	_clear()
	_back_target = "main"
	garage.focus("hero")
	var drift := mode == "drift"
	_header("DRIFT LIBERO" if drift else "GARA RAPIDA", "Scegli la pista")
	var ids: Array = Tracks.DRIFT_TRACKS if drift else Tracks.RACE_TRACKS
	var col := _column(Vector2(70, 190), 10)
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	card.position = Vector2(-700, 160)
	card.custom_minimum_size = Vector2(620, 0)
	card.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.MAGENTA if drift else UiTheme.CYAN))
	_page.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var tname := _label("", UiTheme.title_font(), 32, UiTheme.WHITE)
	v.add_child(tname)
	var tdist := _label("", UiTheme.body_font(), 22, UiTheme.CYAN)
	v.add_child(tdist)
	var map := TrackMap.new()
	map.custom_minimum_size = Vector2(580, 420)
	map.accent = UiTheme.MAGENTA if drift else UiTheme.CYAN
	v.add_child(map)
	var tdesc := _label("", UiTheme.body_font(), 22, UiTheme.WHITE)
	tdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tdesc.custom_minimum_size = Vector2(580, 0)
	v.add_child(tdesc)
	var trec := _label("", UiTheme.num_font(), 24, UiTheme.LIME)
	v.add_child(trec)
	var make_ev := func(id: String) -> Dictionary:
		var lay: Dictionary = Tracks.TRACKS[id]
		var laps := int(_opt["laps"]) if int(_opt["laps"]) > 0 else int(lay.get("laps", 3)) + (1 if drift else 0)
		var ev := {"id": "freedrift" if drift else "quick", "name": ("Drift libero" if drift else "Gara rapida") + " · " + str(lay["name"]),
			"track": id, "reward": 500 if drift else 800, "unlock": 0, "laps": laps}
		if drift:
			ev.merge({"type": "drift", "ai": 0, "target": 50000})
		else:
			var ai := int(_opt["ai"])
			ev.merge({"type": "circuit" if ai > 0 else "time", "ai": ai, "skill": float(DIFFS[int(_opt["diff"])][1]),
				"target_time": 9999.0, "reward": 800 + 200 * ai * int(_opt["diff"])})
		return ev
	var shown := [ids[0]]
	var refresh := func() -> void:
		var id: String = shown[0]
		var lay: Dictionary = Tracks.TRACKS[id]
		var ev: Dictionary = make_ev.call(id)
		var venue := "  ·  CHIUSA" if lay.get("venue", "") == "drift" else ""
		tname.text = str(lay["name"])
		tdist.text = "%d giri%s" % [int(ev["laps"]), venue]
		tdesc.text = str(lay.get("desc", ""))
		var r: Dictionary = Game.records.get(id, {})
		var parts := []
		if float(r.get("lap", 0.0)) > 0.0:
			parts.append("Record giro  %s" % preload("res://scripts/ui/hud.gd").fmt_time(float(r["lap"])))
		if int(r.get("drift", 0)) > 0:
			parts.append("Record drift  %s" % UiTheme.money(int(r["drift"])).substr(2))
		trec.text = "  ·  ".join(parts) if not parts.is_empty() else "Nessun record: segna il primo"
		map.set_layout(lay)
	for id in ids:
		var lay: Dictionary = Tracks.TRACKS[id]
		var b := _button(col, str(lay["name"]).to_upper(), func() -> void: start_event.emit(make_ev.call(id)))
		b.focus_entered.connect(func() -> void:
			shown[0] = id
			refresh.call())
	# Options: cycle with INVIO or ← →.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	col.add_child(spacer)
	var opts := [["laps", "GIRI", [0, 1, 2, 3, 5, 8]]]
	if not drift:
		opts.append(["ai", "AVVERSARI", [0, 1, 2, 3, 4, 5]])
		opts.append(["diff", "DIFFICOLTÀ", [0, 1, 2, 3]])
	for o in opts:
		var key: String = o[0]
		var vals: Array = o[2]
		var ob := _button(col, "", func() -> void: pass)
		ob.custom_minimum_size = Vector2(440, 46)
		var label_of := func() -> String:
			var val: int = _opt[key]
			var txt := str(val)
			if key == "laps" and val == 0:
				txt = "PISTA"
			elif key == "diff":
				txt = DIFFS[val][0]
			elif key == "ai" and val == 0:
				txt = "NESSUNO (CRONO)"
			return "%s   ◀ %s ▶" % [o[1], txt]
		ob.text = label_of.call()
		var step := func(dir: int) -> void:
			var i := vals.find(int(_opt[key]))
			_opt[key] = vals[(i + dir + vals.size()) % vals.size()]
			ob.text = label_of.call()
			Sfx.ui("move", -6.0)
			refresh.call()
		ob.pressed.connect(step.bind(1))
		ob.gui_input.connect(func(e: InputEvent) -> void:
			if e.is_action_pressed("ui_left"):
				step.call(-1)
				ob.accept_event()
			elif e.is_action_pressed("ui_right"):
				step.call(1)
				ob.accept_event())
	refresh.call()
	_hint("↑↓ scegli · INVIO parti · opzioni: ← → · ESC indietro")
	_focus_first(col)


# --------------------------------------------------------------------------------------
# Garage
# --------------------------------------------------------------------------------------

const CATS := [
	["PRESTAZIONI", "perf", "engine"],
	["CARROZZERIA", "body", "front"],
	["VERNICE", "paint", "default"],
	["VINILI", "vinyl", "side"],
	["ADESIVI E VETRI", "decals", "glass"],
	["CERCHI", "rims", "wheel"],
	["LUCI, NEON E FUMO", "lights", "lights"],
	["ASSETTO", "stance", "stance"],
]
const DRIVE_NAMES := ["Trazione anteriore", "Trazione posteriore", "Integrale"]
const ENGINE_NAMES := {"i4": "4 cilindri turbo", "i6": "6 in linea biturbo", "rotary": "Rotativo birotore",
	"v8": "V8 aspirato", "flat4": "Boxer 4 turbo", "v12": "V12"}


func show_garage() -> void:
	_clear()
	_back_target = "main"
	_cfg = Game.car_config().duplicate(true)
	garage.show_car(_cfg)
	garage.focus("default")
	_header("GARAGE", CarStats.CARS[_cfg["car"]]["name"])
	var col := _column(Vector2(70, 190), 8)
	for c in CATS:
		var b := _button(col, c[0], show_category.bind(c[1], c[2]))
		b.custom_minimum_size = Vector2(360, 54)
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	card.position = Vector2(-560, -300)
	_page.add_child(card)
	_stats_box = VBoxContainer.new()
	card.add_child(_stats_box)
	_stats_into(_stats_box, _cfg)
	_hint("Le modifiche estetiche si pagano all'applicazione · ESC indietro")
	_focus_first(col)


func show_category(cat: String, cam: String) -> void:
	_clear()
	_back_target = "garage"
	_cat = cat
	garage.focus(cam)
	var title: String = ""
	for c in CATS:
		if c[1] == cat:
			title = c[0]
	_header(title, CarStats.CARS[_cfg["car"]]["name"])
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(60, 180)
	scroll.size = Vector2(620, 760)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	_list.custom_minimum_size = Vector2(600, 0)
	scroll.add_child(_list)
	_detail = _label("", UiTheme.body_font(), 22, UiTheme.WHITE)
	_detail.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_detail.position = Vector2(70, -110)
	_page.add_child(_detail)
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	card.position = Vector2(-560, -300)
	_page.add_child(card)
	_stats_box = VBoxContainer.new()
	card.add_child(_stats_box)
	_stats_into(_stats_box, _cfg)
	match cat:
		"perf":
			_perf_list()
		"body":
			_body_list()
		"paint":
			_paint_list()
		"vinyl":
			_vinyl_list()
		"rims":
			_rim_list()
		"lights":
			_lights_list()
		"decals":
			_decals_list()
		"stance":
			_stance_list()
	_hint("INVIO compra/applica · ESC indietro")
	_focus_first(_list)


func _refresh_stats(preview: Dictionary) -> void:
	for c in _stats_box.get_children():
		c.queue_free()
	_stats_into(_stats_box, preview, _cfg)


func _commit(new_cfg: Dictionary, price: int) -> bool:
	if price > 0 and not Game.spend(price):
		Sfx.ui("error")
		_detail.text = "Non hai abbastanza soldi."
		return false
	if price > 0:
		Sfx.ui("buy")
	_cfg = new_cfg.duplicate(true)
	Game.set_car_config(_cfg)
	garage.show_car(_cfg)
	if garage.has_method("rev"):
		garage.rev(1)
	return true


func _perf_list() -> void:
	for k in CarStats.PERF_ORDER:
		var part: Dictionary = CarStats.PERF[k]
		var cur := int(_cfg["perf"][k])
		var nxt := cur + 1
		var txt := "%s  ·  %s" % [part["name"], CarStats.LEVEL_NAMES[cur]]
		if nxt <= 3:
			txt += "   →  %s  %s" % [CarStats.LEVEL_NAMES[nxt], UiTheme.money(part["price"][nxt])]
		else:
			txt += "   ·  MAX"
		var b := _button(_list, txt, func() -> void:
			if nxt > 3:
				return
			var n := _cfg.duplicate(true)
			n["perf"][k] = nxt
			if _commit(n, int(part["price"][nxt])):
				show_category("perf", "engine"), "", nxt > 3)
		b.custom_minimum_size = Vector2(600, 54)
		b.focus_entered.connect(func() -> void:
			_detail.text = part["desc"]
			if nxt <= 3:
				var n := _cfg.duplicate(true)
				n["perf"][k] = nxt
				_refresh_stats(n))


func _variant_row(slot: String, cam: String) -> void:
	var info: Dictionary = CarStats.VISUAL[slot]
	var cur := int(_cfg["vis"].get(slot, 0))
	for i in int(info["count"]):
		var label := "Serie" if i == 0 else "Kit %d" % i
		if slot == "spoiler" and i == 0:
			label = "Nessuno"
		elif slot == "widebody":
			label = CarStats.WIDEBODY_NAMES[i]
		var price := 0 if i == 0 else int(info["price"]) * (1 + i / 2)
		var txt := "%s  ·  %s%s" % [info["name"], label, ("   ✔" if i == cur else "   %s" % UiTheme.money(price) if price > 0 else "")]
		var b := _button(_list, txt, func() -> void:
			if i == cur:
				return
			var n := _cfg.duplicate(true)
			n["vis"][slot] = i
			if _commit(n, price):
				show_category(_cat, cam))
		b.custom_minimum_size = Vector2(600, 50)
		b.focus_entered.connect(func() -> void:
			garage.focus(cam)
			var n := _cfg.duplicate(true)
			n["vis"][slot] = i
			garage.show_car(n))


func _body_list() -> void:
	for s in [["widebody", "widebody"], ["bumper_f", "front"], ["bumper_r", "rear"], ["skirt", "side"],
			["spoiler", "rear"], ["hood", "front"], ["roof_scoop", "top"], ["exhaust_tip", "rear"]]:
		_variant_row(s[0], s[1])


func _swatches(title: String, key: String, colors: Array, price: int, cam := "default") -> void:
	_list.add_child(_label(title, UiTheme.title_font(), 16, UiTheme.CYAN))
	var grid := GridContainer.new()
	grid.columns = 10
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_list.add_child(grid)
	for c in colors:
		var b := Button.new()
		b.custom_minimum_size = Vector2(52, 44)
		var sb := UiTheme.box(Color(c), 0, 3 if str(_cfg.get(key, "")) == c else 0, UiTheme.WHITE, 0)
		b.add_theme_stylebox_override("normal", sb)
		var sbh := UiTheme.box(Color(c), 0, 4, UiTheme.LIME, 0)
		b.add_theme_stylebox_override("hover", sbh)
		b.add_theme_stylebox_override("focus", sbh)
		b.add_theme_stylebox_override("pressed", sbh)
		b.focus_entered.connect(func() -> void:
			Sfx.ui("move", -8.0)
			if cam != "default":
				garage.focus(cam)
			var n := _cfg.duplicate(true)
			n[key] = c
			garage.show_car(n)
			if key == "smoke":
				garage.preview_smoke()
			_detail.text = "%s  %s" % [title, UiTheme.money(price)])
		b.mouse_entered.connect(b.grab_focus)
		b.pressed.connect(func() -> void:
			var n := _cfg.duplicate(true)
			n[key] = c
			if _commit(n, price):
				Sfx.ui("select")
				show_category(_cat, cam))
		grid.add_child(b)


func _paint_list() -> void:
	_swatches("COLORE CARROZZERIA", "paint", CarStats.PALETTE, 600)
	_list.add_child(_label("FINITURA", UiTheme.title_font(), 16, UiTheme.CYAN))
	for i in CarStats.FINISHES.size():
		var f: Array = CarStats.FINISHES[i]
		var cur := int(_cfg.get("finish", 1)) == i
		var b := _button(_list, "%s%s" % [f[0], "   ✔" if cur else "   %s" % UiTheme.money(800)], func() -> void:
			var n := _cfg.duplicate(true)
			n["finish"] = i
			if _commit(n, 0 if cur else 800):
				show_category("paint", "default"))
		b.custom_minimum_size = Vector2(600, 48)
		b.focus_entered.connect(func() -> void:
			var n := _cfg.duplicate(true)
			n["finish"] = i
			garage.show_car(n))
	_swatches("COLORE PERLA (riflesso)", "vinyl_color2", CarStats.NEON + ["#ffc400", "#ff6a00", "#3cff6e"], 300)


func _vinyl_list() -> void:
	for i in CarStats.VINYLS.size():
		var cur := int(_cfg.get("vinyl", 0)) == i
		var price := 0 if i == 0 else 1200
		var b := _button(_list, "%s%s" % [CarStats.VINYLS[i], "   ✔" if cur else ("   %s" % UiTheme.money(price) if price > 0 else "")], func() -> void:
			var n := _cfg.duplicate(true)
			n["vinyl"] = i
			if _commit(n, 0 if cur else price):
				show_category("vinyl", "side"))
		b.custom_minimum_size = Vector2(600, 48)
		b.focus_entered.connect(func() -> void:
			var n := _cfg.duplicate(true)
			n["vinyl"] = i
			garage.show_car(n))
	_swatches("COLORE VINILE 1", "vinyl_color", CarStats.PALETTE, 200, "side")
	_swatches("COLORE VINILE 2", "vinyl_color2", CarStats.PALETTE, 200, "side")


func _rim_list() -> void:
	const RIM_NAMES := ["Razza 5", "Rete", "Doppie razze", "Canale profondo", "Turbina", "Raggi sottili"]
	var cur := int(_cfg["vis"].get("rim", 0))
	for i in RIM_NAMES.size():
		var price := 0 if i == cur else 1500
		var b := _button(_list, "%s%s" % [RIM_NAMES[i], "   ✔" if i == cur else "   %s" % UiTheme.money(price)], func() -> void:
			var n := _cfg.duplicate(true)
			n["vis"]["rim"] = i
			if _commit(n, price):
				show_category("rims", "wheel"))
		b.custom_minimum_size = Vector2(600, 48)
		b.focus_entered.connect(func() -> void:
			var n := _cfg.duplicate(true)
			n["vis"]["rim"] = i
			garage.show_car(n))
	_swatches("COLORE CERCHI", "rim_color", ["#c8ccd2", "#f2f2f4", "#101014", "#3a3d45", "#c8a24a", "#ff2a2a", "#d4ff1f", "#00b4ff", "#ff6a00", "#7a1020"], 400, "wheel")
	_swatches("PINZE FRENO", "caliper", ["#d01a1a", "#ffc400", "#1e4dff", "#d4ff1f", "#101014", "#f2f2f4", "#ff6a00", "#c32bff", "#00d0a8", "#ff2bb4"], 250, "wheel")


## One row per option of an int config key: focus previews, press buys/applies.
func _choice(title: String, key: String, names: Array, price: int, cam: String, hint := "") -> void:
	_list.add_child(_label(title, UiTheme.title_font(), 16, UiTheme.CYAN))
	var cur := int(_cfg.get(key, 0))
	for i in names.size():
		var is_cur := i == cur
		var p := 0 if (is_cur or i == 0) else price
		var txt := "%s%s" % [names[i], "   ✔" if is_cur else ("   %s" % UiTheme.money(p) if p > 0 else "")]
		var b := _button(_list, txt, func() -> void:
			if is_cur:
				return
			var n := _cfg.duplicate(true)
			n[key] = i
			if _commit(n, p):
				show_category(_cat, cam))
		b.custom_minimum_size = Vector2(600, 46)
		b.focus_entered.connect(func() -> void:
			garage.focus(cam)
			var n := _cfg.duplicate(true)
			n[key] = i
			garage.show_car(n)
			_detail.text = hint)


func _lights_list() -> void:
	var on := int(_cfg.get("neon", 0)) > 0
	var b := _button(_list, "Neon sottoscocca: %s%s" % ["ACCESO" if on else "SPENTO", "" if on else "   %s" % UiTheme.money(1500)], func() -> void:
		var n := _cfg.duplicate(true)
		n["neon"] = 0 if on else 1
		if _commit(n, 0 if on else 1500):
			show_category("lights", "under"))
	b.custom_minimum_size = Vector2(600, 50)
	b.focus_entered.connect(func() -> void: garage.focus("under"))
	_swatches("COLORE NEON", "neon_color", CarStats.NEON, 300, "under")
	_choice("ANIMAZIONE NEON", "neon_mode", CarStats.NEON_MODES, 500, "under",
		"Fisso, pulsante o luce che corre avanti e indietro.")
	var hl: Array = []
	for h in CarStats.HEADLIGHTS:
		hl.append(h[0])
	_choice("FARI", "headlight", hl, 600, "lights", "Colore della luce dei fari.")
	var tl: Array = []
	for t in CarStats.TAILLIGHTS:
		tl.append(t[0])
	_choice("FANALI POSTERIORI", "taillight", tl, 500, "tail", "Fanali rossi o fumé.")
	_swatches("FUMO GOMME", "smoke", CarStats.SMOKE, 400, "smoke")


func _decals_list() -> void:
	_choice("ADESIVI", "stickers", CarStats.STICKERS, 300, "sticker",
		"Adesivi originali sui parafanghi. Usano il colore vinile 1.")
	_choice("FASCIA PARASOLE", "sun_strip", CarStats.SUN_STRIPS, 250, "glass", "Fascia in cima al parabrezza.")
	_swatches("COLORE FASCIA", "sun_color", ["#101014", "#f2f2f4", "#ff2a2a", "#00b4ff", "#d4ff1f", "#ff2bb4",
		"#ffc400", "#6a2bff", "#3cff6e", "#ff6a00"], 150, "glass")
	_choice("GRAFICA LUNOTTO", "window_decal", CarStats.WINDOW_DECALS, 250, "tail",
		"Grafica sul lunotto, nel colore vinile 1.")
	_list.add_child(_label("VETRI OSCURATI", UiTheme.title_font(), 16, UiTheme.CYAN))
	const TINTS := ["Chiari", "Leggeri", "Limousine", "Blu notte", "Viola"]
	for i in TINTS.size():
		var cur := int(_cfg.get("tint", 1)) == i
		var bb := _button(_list, "%s%s" % [TINTS[i], "   ✔" if cur else "   %s" % UiTheme.money(350)], func() -> void:
			var n := _cfg.duplicate(true)
			n["tint"] = i
			if _commit(n, 0 if cur else 350):
				show_category("decals", "side"))
		bb.custom_minimum_size = Vector2(600, 46)
		bb.focus_entered.connect(func() -> void:
			garage.focus("side")
			var n := _cfg.duplicate(true)
			n["tint"] = i
			garage.show_car(n))


func _stance_list() -> void:
	const RIDES := [[0.0, "Serie"], [0.5, "Ribassato"], [1.0, "Molto basso"], [1.5, "Rasoterra"]]
	for r in RIDES:
		var cur := absf(float(_cfg.get("ride", 0.0)) - r[0]) < 0.01
		var b := _button(_list, "Altezza: %s%s" % [r[1], "   ✔" if cur else "   %s" % UiTheme.money(500)], func() -> void:
			var n := _cfg.duplicate(true)
			n["ride"] = r[0]
			if _commit(n, 0 if cur else 500):
				show_category("stance", "side"))
		b.custom_minimum_size = Vector2(600, 50)
		b.focus_entered.connect(func() -> void:
			garage.focus("side")
			var n := _cfg.duplicate(true)
			n["ride"] = r[0]
			garage.show_car(n))
	var cam_names: Array = []
	for c in CarStats.CAMBER:
		cam_names.append("Serie" if c == 0.0 else "-%.1f°" % c)
	_choice("CAMPANATURA", "camber", cam_names, 400, "stance", "Ruote inclinate verso l'interno: puro stile.")
	var off_names: Array = []
	for o in CarStats.OFFSET:
		off_names.append("Serie" if o == 0.0 else "+%d mm per lato" % int(round(o * 1000.0)))
	_choice("CANALE CERCHI", "offset", off_names, 400, "stance",
		"Ruote più sporgenti: carreggiata più larga, più stabilità in curva.")
	_drift_slider()


func _drift_slider() -> void:
	_list.add_child(_label("CARATTERE  ·  GRIP ⟷ DRIFT", UiTheme.title_font(), 16, UiTheme.CYAN))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_list.add_child(row)
	row.add_child(_label("GRIP", UiTheme.font("Saira", 700, true, 80), 18, UiTheme.CYAN))
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = float(_cfg.get("drift_setup", 0.5))
	sl.custom_minimum_size = Vector2(420, 40)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	row.add_child(_label("DRIFT", UiTheme.font("Saira", 700, true, 80), 18, UiTheme.MAGENTA))
	var describe := func(v: float) -> String:
		if v < 0.3:
			return "Assetto grip: posteriore piantato, entra pulita e non scappa."
		if v > 0.7:
			return "Assetto drift: coda libera, si mette di traverso e ci resta."
		return "Assetto neutro: equilibrio tra tenuta e voglia di traverso."
	sl.focus_entered.connect(func() -> void:
		garage.focus("top")
		_detail.text = describe.call(sl.value))
	sl.value_changed.connect(func(v: float) -> void:
		Sfx.ui("move", -10.0)
		_cfg["drift_setup"] = v
		Game.set_car_config(_cfg)
		_detail.text = "%s  (%d%% drift, gratis)" % [describe.call(v), int(round(v * 100.0))])


# --------------------------------------------------------------------------------------
# Dealer
# --------------------------------------------------------------------------------------

func show_dealer() -> void:
	_clear()
	_back_target = "main"
	garage.focus("hero")
	_header("LE AUTO", "Tutte nel garage: scegli con cosa correre")
	var col := _column(Vector2(70, 170), 6)
	for id: String in CarStats.CARS:
		var c: Dictionary = CarStats.CARS[id]
		var sel: bool = Game.current == id
		var txt := "%s%s" % [c["name"], "   ·  IN USO" if sel else ""]
		var b := _button(col, txt, func() -> void:
			Game.current = id
			Game.car_config(id)
			Game.save_game()
			Sfx.ui("buy")
			show_dealer())
		b.custom_minimum_size = Vector2(620, 54)
		b.focus_entered.connect(func() -> void:
			var cfg: Dictionary = Game.car_config(id)
			garage.show_car(cfg)
			if _stats_box and is_instance_valid(_stats_box):
				for ch in _stats_box.get_children():
					ch.queue_free()
				_stats_box.add_child(_label(c["name"], UiTheme.title_font(), 30, UiTheme.WHITE))
				_stats_box.add_child(_label("%s  ·  %s" % [c["tag"], CarStats.CLASSES.get(c.get("class", ""), "")], UiTheme.body_font(), 22, UiTheme.CYAN))
				_ability_into(_stats_box, c)
				_character_into(_stats_box, c)
				_stats_into(_stats_box, cfg))
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	card.position = Vector2(-580, -640)
	_page.add_child(card)
	_stats_box = VBoxContainer.new()
	card.add_child(_stats_box)
	_hint("INVIO scegli · le modifiche del garage restano su ogni auto · ESC indietro")
	_focus_first(col)


## Special ability: name in lime, what it does below.
func _ability_into(v: VBoxContainer, c: Dictionary) -> void:
	var ab: Array = CarStats.ABILITIES.get(c.get("ability", ""), [])
	if ab.is_empty():
		return
	v.add_child(_label("★ " + str(ab[0]).to_upper(), UiTheme.heavy_font(), 24, UiTheme.LIME))
	var d := _label(str(ab[1]), UiTheme.body_font(), 19, UiTheme.WHITE)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(500, 0)
	v.add_child(d)


## Drive, engine, weight/torque, drift attitude and a one-line story for the dealer card.
func _character_into(v: VBoxContainer, c: Dictionary) -> void:
	var spec := "%s · %d kg" % [DRIVE_NAMES[int(c["drive"])], int(c["mass"])]
	v.add_child(_label(spec, UiTheme.body_font(), 19, UiTheme.WHITE))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := _label("INDOLE", UiTheme.font("Saira", 700, true, 80), 18, UiTheme.DIM)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 3)
	var d := roundi(float(c.get("drift", 0.5)) * 10.0)
	for i in 10:
		var seg := ColorRect.new()
		seg.custom_minimum_size = Vector2(26, 14)
		seg.color = UiTheme.MAGENTA if i < d else Color(1, 1, 1, 0.08)
		bars.add_child(seg)
	row.add_child(bars)
	row.add_child(_label("drift" if d >= 7 else ("grip" if d <= 4 else "neutra"), UiTheme.body_font(), 18, UiTheme.MAGENTA))
	v.add_child(row)
	if c.has("story"):
		var st := _label(c["story"], UiTheme.body_font(), 18, UiTheme.DIM)
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.custom_minimum_size = Vector2(500, 0)
		v.add_child(st)


# --------------------------------------------------------------------------------------
# Options
# --------------------------------------------------------------------------------------

static func _nearest(vals: Array, v: float) -> int:
	var best := 0
	for i in vals.size():
		if absf(float(vals[i]) - v) < absf(float(vals[best]) - v):
			best = i
	return best


func show_options() -> void:
	_clear()
	_back_target = "main"
	_header("OPZIONI")
	var col := _column(Vector2(70, 200))
	var s := Game.settings
	_button(col, "Cambio: %s" % ("MANUALE (Q/E)" if s["manual"] else "AUTOMATICO"), func() -> void:
		s["manual"] = not s["manual"]
		Game.save_game()
		show_options())
	_button(col, "Pioggia: %s" % ("SÌ" if s["rain"] else "NO"), func() -> void:
		s["rain"] = not s["rain"]
		Game.save_game()
		show_options())
	_button(col, "Grafica: %s" % ["BASSA", "MEDIA", "ALTA"][int(s["quality"])], func() -> void:
		s["quality"] = (int(s["quality"]) + 1) % 3
		Game.save_game()
		show_options())
	_button(col, "Suono motore: %s" % ("PROFONDO (V8)" if s.get("engine_sound", "deep") == "deep" else "ORIGINALE DELL'AUTO"), func() -> void:
		s["engine_sound"] = "car" if s.get("engine_sound", "deep") == "deep" else "deep"
		Game.save_game()
		garage.show_car(Game.car_config())
		show_options())
	_button(col, "Volume auto ed effetti: %d%%" % roundi(float(s.get("car_vol", 0.7)) * 100.0), func() -> void:
		var steps := [0.0, 0.2, 0.35, 0.5, 0.7, 0.85, 1.0]
		var i := _nearest(steps, float(s.get("car_vol", 0.7)))
		s["car_vol"] = steps[(i + 1) % steps.size()]
		Game.apply_audio()
		Game.save_game()
		show_options())
	_button(col, "Volume musica: %d%%" % roundi(float(s.get("music", 0.7)) * 100.0), func() -> void:
		var steps := [0.0, 0.2, 0.35, 0.5, 0.7, 0.85, 1.0]
		var i := _nearest(steps, float(s.get("music", 0.7)))
		s["music"] = steps[(i + 1) % steps.size()]
		Game.apply_audio()
		Game.save_game()
		show_options())
	_button(col, "Ghost miglior giro: %s" % ("SÌ" if s.get("ghost", true) else "NO"), func() -> void:
		s["ghost"] = not s.get("ghost", true)
		Game.save_game()
		show_options())
	_button(col, "Schermo intero: %s" % ("SÌ" if get_window().mode == Window.MODE_FULLSCREEN else "NO"), func() -> void:
		get_window().mode = Window.MODE_WINDOWED if get_window().mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		show_options())
	_hint("Guida: W/S o frecce · A/D sterzo · SPAZIO freno a mano · SHIFT nitro · C camera · R riposiziona · J radio")
	_focus_first(col)


# --------------------------------------------------------------------------------------
# Results
# --------------------------------------------------------------------------------------

func show_results(r: Dictionary) -> void:
	_clear()
	_back_target = "routes"
	garage.focus("hero")
	var won: bool = r["won"]
	var typ: String = r["type"]
	_header("VITTORIA" if won else "RISULTATO", r["event"].get("name", ""))
	var col := _column(Vector2(70, 200), 14)
	var big_txt := ("1°" if won else "%d°" % r["place"]) if typ in ["circuit", "sprint", "drag"] else ("SUPERATO" if won else "NON SUPERATO")
	if r.get("blown", false):
		big_txt = "MOTORE FUSO"
	col.add_child(_label(big_txt, UiTheme.heavy_font(), 110, UiTheme.LIME if won else UiTheme.ORANGE))
	var Hud := preload("res://scripts/ui/hud.gd")
	col.add_child(_label("Tempo          %s" % Hud.fmt_time(r["time"]), UiTheme.num_font(), 30, UiTheme.WHITE))
	if r["best"] > 0.0 and typ == "circuit":
		col.add_child(_label("Giro migliore  %s" % Hud.fmt_time(r["best"]), UiTheme.num_font(), 30, UiTheme.WHITE))
	if typ == "drag":
		var sh: Array = r.get("shifts", [])
		col.add_child(_label("Velocità max   %d km/h" % int(r.get("top_kmh", 0.0)), UiTheme.num_font(), 30, UiTheme.WHITE))
		col.add_child(_label("Cambiate perfette  %d / %d" % [sh.count("perfect"), sh.size()], UiTheme.num_font(), 30, UiTheme.LIME))
	if typ == "drift" or int(r["score"]) > 0:
		col.add_child(_label("Punti drift    %s" % UiTheme.money(int(r["score"])).substr(2), UiTheme.num_font(), 30, UiTheme.MAGENTA))
	if r.get("lap_record", false):
		col.add_child(_label("★ NUOVO RECORD", UiTheme.heavy_font(), 30, UiTheme.LIME))
	if r.get("drift_record", false):
		col.add_child(_label("★ NUOVO RECORD DRIFT", UiTheme.heavy_font(), 30, UiTheme.MAGENTA))
	var ev: Dictionary = r["event"]
	var b := _button(col, "RIPROVA", func() -> void: start_event.emit(ev))
	_button(col, "ALTRO PERCORSO", show_routes.bind(_last_kind))
	_button(col, "MENU", show_main)
	_hint("INVIO riprova · ↓ altre scelte")
	b.grab_focus.call_deferred()


func back() -> void:
	match _back_target:
		"main":
			show_main()
		"garage":
			show_garage()
		"career":
			show_main()
		"modes":
			show_modes()
		"routes":
			show_routes(_last_kind)
		"main_root":
			show_title()
	Sfx.ui("back")


func _unhandled_input(ev: InputEvent) -> void:
	if not visible:
		return
	if _back_target == "title" and _page:   # title screen: any key/click opens the menu
		if ev.is_action_pressed("ui_accept") or (ev is InputEventMouseButton and ev.pressed):
			Sfx.ui("select")
			show_main()
			get_viewport().set_input_as_handled()
		return
	if ev.is_action_pressed("ui_cancel"):
		back()
		get_viewport().set_input_as_handled()
