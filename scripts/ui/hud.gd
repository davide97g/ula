extends CanvasLayer
## In-race HUD: segmented tach arc + digital speed + gear (bottom right), nitro and boost
## bars, position / lap / timers (top), minimap (bottom left), countdown, drift combo,
## centre messages, toast (radio). Everything drawn in code; style from ui_theme.gd.

const UiTheme := preload("res://scripts/ui/ui_theme.gd")

signal gameplay_visibility_changed(visible: bool)

var car: RigidBody3D
var track: Node3D
var others: Array = []          ## [RigidBody3D] for the minimap
var race_info := {}             ## {pos, total, lap, laps, time, best, last, type, score, target}

var _root: Control
var _gauge: Control
var _map: Control
var _top_left: Label
var _top_left_small: Label
var _top_right: Label
var _center: Label
var _center_sub: Label
var _drift: Label
var _drift_mult: Label
var _drift_tags: Label
var _drift_bar: Control
var _drift_grace := 0.0
var _drift_live := false
var _drift_shown := 0
var _drift_pop: Label
var _toast: Label
var _toast_t := 0.0
var _center_t := 0.0
var _speed_fx: ColorRect
var _map_pts: PackedVector2Array = []
var _map_xf := Transform2D()
var _gaps: Label                 ## +1,2 s to the car ahead / -0,8 s to the one behind
var _turn: Control               ## turn arrow before a sharp bend
var _turn_dir := 0.0             ## -1 left, +1 right, 0 none
var _turn_m := 0.0
var _turn_a := 0.0
var _turn_on := false


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.get_theme()
	add_child(_root)
	_gauge = Control.new()
	_gauge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_gauge.scale = Vector2(1.22, 1.22)
	_gauge.position = Vector2(-520, -470)
	_gauge.size = Vector2(400, 300)
	_gauge.draw.connect(_draw_gauge)
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_gauge)
	_map = Control.new()
	_map.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_map.scale = Vector2(1.18, 1.18)
	_map.position = Vector2(36, -345)
	_map.size = Vector2(260, 260)
	_map.draw.connect(_draw_map)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_map)
	_top_left = _lbl(UiTheme.heavy_font(), 104, UiTheme.WHITE)
	_top_left.position = Vector2(44, 6)
	_top_left.add_theme_constant_override("outline_size", 12)
	_top_left_small = _lbl(UiTheme.heavy_font(), 30, UiTheme.CYAN)
	_top_left_small.position = Vector2(50, 128)
	_gaps = _lbl(UiTheme.num_font(), 26, UiTheme.WHITE)
	_gaps.position = Vector2(50, 170)
	_gaps.size = Vector2(420, 70)
	_turn = Control.new()
	_turn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_turn.position = Vector2(-90, 300)
	_turn.size = Vector2(180, 150)
	_turn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_turn.draw.connect(_draw_turn)
	_root.add_child(_turn)
	_top_right = _lbl(UiTheme.num_font(), 26, UiTheme.WHITE)
	_top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_top_right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_top_right.position = Vector2(-460, 32)
	_top_right.size = Vector2(420, 120)
	_center = _lbl(UiTheme.heavy_font(), 150, UiTheme.LIME)
	_center.set_anchors_preset(Control.PRESET_CENTER)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.size = Vector2(1400, 200)
	_center.position = Vector2(-700, -260)
	_center.add_theme_constant_override("outline_size", 10)
	_center.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_center_sub = _lbl(UiTheme.body_font(), 34, UiTheme.WHITE)
	_center_sub.set_anchors_preset(Control.PRESET_CENTER)
	_center_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_sub.size = Vector2(1400, 60)
	_center_sub.position = Vector2(-700, -70)
	_drift = _lbl(UiTheme.heavy_font(), 84, UiTheme.MAGENTA)
	_drift.add_theme_constant_override("outline_size", 12)
	_drift.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drift.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift.size = Vector2(800, 110)
	_drift.position = Vector2(-400, 130)
	_drift.pivot_offset = Vector2(400, 55)
	_drift_mult = _lbl(UiTheme.heavy_font(), 46, UiTheme.LIME)
	_drift_mult.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drift_mult.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_mult.size = Vector2(800, 44)
	_drift_mult.position = Vector2(-400, 80)
	_drift_mult.pivot_offset = Vector2(400, 22)
	_drift_bar = Control.new()
	_drift_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drift_bar.position = Vector2(-160, 246)
	_drift_bar.size = Vector2(320, 8)
	_drift_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drift_bar.draw.connect(_draw_drift_bar)
	_root.add_child(_drift_bar)
	_drift_tags = _lbl(UiTheme.title_font(), 20, UiTheme.CYAN)
	_drift_tags.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drift_tags.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_tags.size = Vector2(800, 120)
	_drift_tags.position = Vector2(-400, 262)
	_drift_pop = _lbl(UiTheme.heavy_font(), 48, UiTheme.LIME)
	_drift_pop.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drift_pop.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_pop.size = Vector2(800, 120)
	_drift_pop.position = Vector2(-400, 150)
	_drift_pop.modulate.a = 0.0
	_toast = _lbl(UiTheme.heavy_font(), 34, UiTheme.LIME)
	_toast.add_theme_constant_override("outline_size", 10)
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.size = Vector2(1000, 40)
	_toast.position = Vector2(-500, -150)
	# Speed post effect (full screen, under the HUD widgets).
	_speed_fx = ColorRect.new()
	_speed_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_speed_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/speed_fx.gdshader")
	_speed_fx.material = sm
	add_child(_speed_fx)
	move_child(_speed_fx, 0)


func _lbl(f: Font, size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(l)
	return l


func set_track(t: Node3D) -> void:
	track = t
	var pts: PackedVector3Array = t.pts
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in pts:
		mn = mn.min(Vector2(p.x, p.z))
		mx = mx.max(Vector2(p.x, p.z))
	var size := mx - mn
	var s := 230.0 / maxf(size.x, size.y)
	var off := Vector2(130, 130) - (mn + size * 0.5) * s
	_map_xf = Transform2D(0.0, Vector2(s, s), 0.0, off)
	_map_pts.clear()
	for i in range(0, pts.size(), 3):
		_map_pts.append(_map_xf * Vector2(pts[i].x, pts[i].z))
	_map_pts.append(_map_pts[0])


func show_center(text: String, sub := "", dur := 1.2, col := UiTheme.LIME) -> void:
	_center.text = text
	_center_sub.text = sub
	_center.add_theme_color_override("font_color", col)
	_center_t = dur
	_center.scale = Vector2(1.25, 1.25)
	_center.pivot_offset = _center.size * 0.5
	var tw := create_tween()
	tw.tween_property(_center, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 3.0


## Live drift chain (from drift_scorer.gd). grace 0..1 = time left before it banks.
func drift_update(chain: int, mult: int, grace: float, sliding: bool, tags: Array) -> void:
	_drift_grace = grace
	_drift_live = chain > 0
	if chain <= 0:
		_drift.text = ""
		_drift_mult.text = ""
		_drift_tags.text = ""
		_drift_shown = 0
		_drift_bar.queue_redraw()
		return
	if mult > 1 and _drift_mult.text != "x%d" % mult:
		_drift_mult.scale = Vector2(1.6, 1.6)
		create_tween().tween_property(_drift_mult, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_drift_mult.text = "x%d" % mult if mult > 1 else "DRIFT"
	_drift_mult.add_theme_color_override("font_color", UiTheme.LIME if mult < 5 else (UiTheme.ORANGE if mult < 8 else UiTheme.RED))
	# Count up smoothly instead of jumping.
	_drift_shown = int(lerpf(_drift_shown, chain, 0.35)) if absi(chain - _drift_shown) > 3 else chain
	_drift.text = _fmt(_drift_shown)
	_drift.add_theme_color_override("font_color", UiTheme.MAGENTA if sliding else UiTheme.WHITE)
	_drift.scale = Vector2.ONE * (1.0 + (0.04 * sin(Time.get_ticks_msec() * 0.03) if sliding else 0.0))
	var lines := PackedStringArray()
	for t in tags:
		lines.append(str(t))
	_drift_tags.text = "\n".join(lines)
	_drift_bar.queue_redraw()


func drift_banked(points: int) -> void:
	_drift_pop_show("+" + _fmt(points), UiTheme.LIME)


func drift_lost(points: int, reason: String) -> void:
	_drift_pop_show("%s  -%s" % [reason, _fmt(points)], UiTheme.RED)


## Kept for callers of the old API.
func set_drift(score: int, mult: int, banked: bool) -> void:
	if banked:
		drift_banked(score)


## Short style callout (near miss, etc.) in the drift popup slot.
func style_pop(text: String, col := UiTheme.CYAN) -> void:
	if _drift_live:
		return      # a drift chain is on screen: don't cover it
	_drift_pop_show(text, col)


func _drift_pop_show(text: String, col: Color) -> void:
	_drift_pop.text = text
	_drift_pop.add_theme_color_override("font_color", col)
	_drift_pop.position = Vector2(-400, 150)
	_drift_pop.modulate.a = 1.0
	_drift_pop.scale = Vector2(1.3, 1.3)
	_drift_pop.pivot_offset = Vector2(400, 30)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_drift_pop, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_drift_pop, "position:y", 60.0, 1.3).set_delay(0.5).set_ease(Tween.EASE_IN)
	tw.tween_property(_drift_pop, "modulate:a", 0.0, 0.5).set_delay(1.2)


func _draw_drift_bar() -> void:
	if not _drift_live:
		return
	var w := _drift_bar.size.x
	var sk := 6.0
	var bg := PackedVector2Array([Vector2(sk, 0), Vector2(w, 0), Vector2(w - sk, 8), Vector2(0, 8)])
	_drift_bar.draw_colored_polygon(bg, Color(0, 0, 0, 0.5))
	var fw := w * _drift_grace
	if fw > sk:
		var fg := PackedVector2Array([Vector2(sk, 0), Vector2(fw, 0), Vector2(fw - sk, 8), Vector2(0, 8)])
		_drift_bar.draw_colored_polygon(fg, UiTheme.CYAN.lerp(UiTheme.RED, 1.0 - _drift_grace))


func _fmt(n: int) -> String:
	return UiTheme.money(n).substr(2)


static func fmt_time(t: float) -> String:
	if t <= 0.0 or t > 5999.0:
		return "--:--.--"
	var m := int(t / 60.0)
	var s := fmod(t, 60.0)
	return "%d:%05.2f" % [m, s]


func _process(delta: float) -> void:
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_center_t -= delta
	_center.modulate.a = clampf(_center_t * 3.0, 0.0, 1.0)
	_center_sub.modulate.a = _center.modulate.a
	var ri := race_info
	var typ: String = ri.get("type", "circuit")
	if typ in ["circuit", "sprint", "drag"]:
		_top_left.text = "%d°" % int(ri.get("pos", 1))
		_top_left.add_theme_color_override("font_color", UiTheme.LIME if int(ri.get("pos", 1)) == 1 else UiTheme.WHITE)
		if ri.has("to_go"):   # point to point: distance to the finish
			var m := float(ri.to_go)
			_top_left_small.text = ("SU %d  ·  " % int(ri.get("total", 1))) + (("%.1f KM ALL'ARRIVO" % (m / 1000.0)).replace(".", ",") if m >= 1000.0 else "%d M ALL'ARRIVO" % int(m))
		else:
			_top_left_small.text = "SU %d  ·  GIRO %d/%d" % [int(ri.get("total", 1)), mini(ri.get("lap", 1), ri.get("laps", 1)), ri.get("laps", 1)]
		var gl := []
		if ri.has("gap_ahead"):
			gl.append("DAVANTI  +%s s" % ("%.1f" % float(ri.gap_ahead)).replace(".", ","))
		if ri.has("gap_behind"):
			gl.append("DIETRO   −%s s" % ("%.1f" % float(ri.gap_behind)).replace(".", ","))
		_gaps.text = "\n".join(gl)
	else:
		_gaps.text = ""
	if typ in ["circuit", "sprint", "drag"]:
		pass
	elif typ == "drift":
		_top_left.text = _fmt(int(ri.get("score", 0)))
		_top_left_small.text = "PUNTI DRIFT · OBIETTIVO %s   GIRO %d/%d" % [_fmt(int(ri.get("target", 0))), mini(ri.get("lap", 1), ri.get("laps", 1)), ri.get("laps", 1)]
	elif typ == "time":
		_top_left.text = fmt_time(ri.get("time", 0.0))
		var tt := float(ri.get("target_time", 0.0))
		if tt >= 9000.0:   # free time trial: no target, show the lap and the best lap
			var best := float(ri.get("best", 0.0))
			_top_left_small.text = "GIRO %d/%d   MIGLIORE %s" % [mini(ri.get("lap", 1), ri.get("laps", 1)), ri.get("laps", 1),
				fmt_time(best) if best > 0.0 else "--:--.--"]
		else:
			_top_left_small.text = "OBIETTIVO %s" % fmt_time(tt)
	else:
		_top_left.text = ""
		_top_left_small.text = ""
	if ri.has("to_go"):
		_top_right.text = "TEMPO  %s" % fmt_time(ri.get("time", 0.0))
	else:
		_top_right.text = "TEMPO  %s\nGIRO   %s\nMIGLIORE %s" % [fmt_time(ri.get("time", 0.0)), fmt_time(ri.get("lap_time", 0.0)), fmt_time(ri.get("best", 0.0))]
	if car and is_instance_valid(car):
		var sm := _speed_fx.material as ShaderMaterial
		var k := clampf((car.speed_kmh - 90.0) / 200.0, 0.0, 1.0)
		sm.set_shader_parameter("amount", k)
		var n: float = float(sm.get_shader_parameter("nitro") if sm.get_shader_parameter("nitro") != null else 0.0)
		sm.set_shader_parameter("nitro", move_toward(n, 1.0 if car.nos_active else 0.0, delta * 3.0))
	_gauge.queue_redraw()
	_map.queue_redraw()
	_turn_a = move_toward(_turn_a, 1.0 if _turn_on else 0.0, delta * 5.0)
	_turn.queue_redraw()


## Turn warning (race.gd sets it): dir -1 left / +1 right, metres to the bend; 0 fades it out.
func set_turn(dir: float, metres: float) -> void:
	_turn_on = dir != 0.0
	if _turn_on:
		_turn_dir = dir
		_turn_m = metres


func _draw_turn() -> void:
	if _turn_a <= 0.01 or _turn_dir == 0.0:
		return
	var a := _turn_a
	var c := Vector2(90, 62)
	var d := _turn_dir if _turn_dir != 0.0 else 1.0
	var col := Color(UiTheme.LIME, a)
	var sh := Color(0, 0, 0, 0.55 * a)
	# chevron pair pointing to the bend
	for k in 2:
		var o := Vector2(d * (k * 34.0 - 17.0), 0)
		var p := PackedVector2Array([c + o + Vector2(-d * 22, -40), c + o + Vector2(d * 22, 0), c + o + Vector2(-d * 22, 40)])
		_turn.draw_polyline(p, sh, 22.0, true)
		_turn.draw_polyline(p, col, 13.0, true)
	if _turn_on:
		var t := "%d m" % int(round(_turn_m / 10.0) * 10.0)
		_turn.draw_string(UiTheme.heavy_font(), Vector2(0, 138), t, HORIZONTAL_ALIGNMENT_CENTER, 180, 30, Color(1, 1, 1, a))


func _draw_gauge() -> void:
	if car == null or not is_instance_valid(car):
		return
	var g := _gauge
	var c := Vector2(250, 190)
	var r := 150.0
	var redline: float = car.redline
	var max_rpm := ceilf(redline / 1000.0 + 0.5) * 1000.0
	var a0 := deg_to_rad(150.0)
	var a1 := deg_to_rad(390.0)
	# backing disc
	g.draw_circle(c, r + 24, Color(0.0, 0.0, 0.0, 0.45))
	g.draw_arc(c, r + 22, 0, TAU, 96, Color(UiTheme.CYAN, 0.25), 2.0, true)
	# segments
	var segs := 48
	var rpm_k: float = car.rpm / max_rpm
	for i in segs:
		var t0 := float(i) / segs
		var t1 := (i + 0.72) / segs
		var aa := lerpf(a0, a1, t0)
		var ab := lerpf(a0, a1, t1)
		var lit := t0 <= rpm_k
		var red := t0 * max_rpm >= redline - 500.0
		var col := UiTheme.RED if red else (UiTheme.LIME if t0 > 0.62 else UiTheme.CYAN)
		if not lit:
			col = Color(col, 0.13)
		var inner := r - 22.0 - (6.0 if lit else 0.0)
		var pts := PackedVector2Array([c + Vector2.from_angle(aa) * inner, c + Vector2.from_angle(aa) * r,
			c + Vector2.from_angle(ab) * r, c + Vector2.from_angle(ab) * inner])
		g.draw_colored_polygon(pts, col)
	# numbers
	var f := UiTheme.num_font()
	for k in int(max_rpm / 1000.0) + 1:
		var a := lerpf(a0, a1, k * 1000.0 / max_rpm)
		var p := c + Vector2.from_angle(a) * (r - 44.0) - Vector2(7, -7)
		g.draw_string(f, p, str(k), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.75))
	# needle
	var na := lerpf(a0, a1, clampf(rpm_k, 0.0, 1.0))
	g.draw_line(c + Vector2.from_angle(na) * 20.0, c + Vector2.from_angle(na) * (r + 6.0), UiTheme.WHITE, 4.0, true)
	g.draw_circle(c, 14, UiTheme.BG)
	g.draw_arc(c, 14, 0, TAU, 32, UiTheme.LIME, 2.0, true)
	# speed + gear
	var hf := UiTheme.heavy_font()
	var spd := str(int(round(car.speed_kmh)))
	g.draw_string(hf, c + Vector2(-110, 92), spd, HORIZONTAL_ALIGNMENT_RIGHT, 160, 78, UiTheme.WHITE)
	g.draw_string(UiTheme.title_font(), c + Vector2(56, 90), "KM/H", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.DIM)
	var gear_txt := "R" if car.gear == -1 else str(car.gear)
	var gcol := UiTheme.RED if car.on_limiter else (UiTheme.LIME if car.shifting > 0.0 else UiTheme.WHITE)
	g.draw_string(hf, c + Vector2(-26, 22), gear_txt, HORIZONTAL_ALIGNMENT_CENTER, 52, 56, gcol)
	# shift light
	if car.rpm > redline * 0.9 and car.gear > 0:
		g.draw_circle(c + Vector2(0, -60), 9, UiTheme.RED if fmod(Time.get_ticks_msec() / 80.0, 2.0) < 1.0 else UiTheme.LIME)
	# nitro bar (left of the gauge, vertical segments)
	var nos_x := 34.0
	g.draw_string(UiTheme.title_font(), Vector2(nos_x - 8, 292), "N₂O", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiTheme.CYAN)
	var cap: float = car.nos_capacity
	for i in 12:
		var y := 268.0 - i * 18.0
		var lit2: bool = cap > 0.0 and car.nos >= (i + 0.5) / 12.0
		var col2 := UiTheme.CYAN if not car.nos_active else UiTheme.WHITE
		g.draw_rect(Rect2(nos_x, y - 12, 26, 13), col2 if lit2 else Color(col2, 0.12))
	# boost bar
	g.draw_string(UiTheme.title_font(), Vector2(82, 292), "BOOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.MAGENTA)
	var bh: float = car.boost * 216.0
	g.draw_rect(Rect2(82, 270 - 216, 8, 216), Color(UiTheme.MAGENTA, 0.12))
	g.draw_rect(Rect2(82, 270 - bh, 8, bh), UiTheme.MAGENTA)


func _draw_map() -> void:
	if _map_pts.is_empty():
		return
	var g := _map
	g.draw_circle(Vector2(130, 130), 136, Color(0, 0, 0, 0.5))
	g.draw_arc(Vector2(130, 130), 136, 0, TAU, 96, Color(UiTheme.CYAN, 0.35), 2.0, true)
	g.draw_polyline(_map_pts, Color(1, 1, 1, 0.12), 9.0, true)
	g.draw_polyline(_map_pts, Color(UiTheme.CYAN, 0.8), 3.0, true)
	for o in others:
		if is_instance_valid(o):
			var p: Vector2 = _map_xf * Vector2(o.global_position.x, o.global_position.z)
			g.draw_circle(p, 6, UiTheme.MAGENTA)
	if car and is_instance_valid(car):
		var p: Vector2 = _map_xf * Vector2(car.global_position.x, car.global_position.z)
		var f := -car.global_basis.z
		var d := Vector2(f.x, f.z).normalized()
		var tri := PackedVector2Array([p + d * 11.0, p + d.rotated(2.5) * 8.0, p + d.rotated(-2.5) * 8.0])
		g.draw_colored_polygon(tri, UiTheme.LIME)
