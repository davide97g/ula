extends Node
## Drag race (event type "drag"): 800 m on a straight of the real Statale, manual gearbox.
##  - The car keeps its lane by itself; A/D (steer) hops to the other lane.
##  - Every upshift gets a grade from the revs at the moment of the shift:
##      PERFETTA (in the green band) = a kick forward + a sip of nitro, BUONA, PRESTO, TARDI.
##    Cambio F1 (CarStats ability "f1") doubles the green band.
##  - Sitting on the limiter cooks the engine: warning at 1.4 s, MOTORE FUSO at 3 s (race lost).
##  - Big shift-light bar + gear and grade in the middle of the screen (own CanvasLayer).
## Runs after player_input.gd (physics priority) and overrides the steering only.

const GREEN := [0.90, 0.975]
const GREEN_F1 := [0.83, 0.985]
const GRADES := {
	"perfect": ["CAMBIATA PERFETTA", Color("#c8ff1a")],
	"good": ["BUONA", Color("#19e3ff")],
	"early": ["PRESTO", Color("#ffb020")],
	"late": ["TARDI", Color("#ff4a2a")],
}

signal blown

var race: Node
var track: Node3D
var car: RigidBody3D
var hud: CanvasLayer
var shifts: Array[String] = []
var top_kmh := 0.0
var engine_heat := 0.0                ## seconds on the limiter (cools when off it)
var dead := false

var _i := 0
var _lane := -1.0                     ## -1 / +1: side of the carriageway for the player
var rivals: Array = []                ## [car, lane, idx] kept in their lane by the same assist
var _steer_was := 0.0
var _limiter_hold := 0.0              ## limiter time since the last shift (for "TARDI")
var _layer: CanvasLayer
var _panel: Control
var _grade_lbl: Label
var _gear_lbl: Label
var _heat_lbl: Label
var _grade_t := 0.0
var _bot := "--autodrive" in OS.get_cmdline_user_args()


func setup(r: Node, t: Node3D, c: RigidBody3D, h: CanvasLayer, lane: float) -> void:
	race = r
	track = t
	car = c
	hud = h
	_lane = lane
	process_physics_priority = 10
	car.manual = true
	car.shifted.connect(_on_shift)
	_build_ui()


func _band() -> Array:
	return GREEN_F1 if str(car.get("ability")) == "f1" else GREEN


func _on_shift(_gear: int, up: bool) -> void:
	if not up or race.state != "racing" or dead:
		return
	var r: float = car.rpm / car.redline
	var g := "early"
	var band := _band()
	if _limiter_hold > 0.25:
		g = "late"
	elif r >= band[0] and r <= band[1] + 0.03:
		g = "perfect"
	elif r >= band[0] - 0.1:
		g = "good"
	shifts.append(g)
	_limiter_hold = 0.0
	if g == "perfect":
		car.apply_central_impulse(-car.global_basis.z * car.mass * 1.3)
		if car.nos_capacity > 0.0:
			car.nos = minf(car.nos + 0.08, 1.0)
	_grade(GRADES[g][0], GRADES[g][1])


func _grade(text: String, col: Color) -> void:
	_grade_lbl.text = text
	_grade_lbl.add_theme_color_override("font_color", col)
	_grade_t = 1.1


func _physics_process(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	# Lane keeping: steer toward the lane centre, A/D tap switches lane.
	var st := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	if absf(st) > 0.5 and absf(_steer_was) <= 0.5:
		_lane = signf(st)
	_steer_was = st
	_i = track.nearest_sample(car.global_position, _i, 30)
	_keep_lane(car, _lane, _i)
	for r: Array in rivals:
		if is_instance_valid(r[0]):
			r[2] = track.nearest_sample(r[0].global_position, r[2], 30)
			_keep_lane(r[0], r[1], r[2])
	if race.state != "racing" or dead:
		return
	if _bot and car.gear >= 1 and car.gear < car.gears.size() and car.shifting <= 0.0 and car.rpm > car.redline * 0.94:
		car.shift_up = true   # --autodrive: shift in the green band
	top_kmh = maxf(top_kmh, car.speed_kmh)
	# Limiter: cook the engine.
	if car.on_limiter or car.rpm > car.redline * 0.985:
		engine_heat += delta
		_limiter_hold += delta
	else:
		engine_heat = maxf(engine_heat - delta * 0.6, 0.0)
	if engine_heat > 3.0:
		dead = true
		car.controls_enabled = false
		_grade("MOTORE FUSO", Color("#ff2a2a"))
		blown.emit()


func _keep_lane(c: RigidBody3D, lane: float, i: int) -> void:
	var v := maxf(float(c.get("forward_speed")), 5.0)
	var ahead: int = mini(i + int(clampf(v * 0.9, 10.0, 40.0) / track.STEP), track.pts.size() - 1)
	var off := lane * clampf(float(track.half_w[ahead]) * 0.48, 1.6, 2.6)
	var target: Vector3 = track.pts[ahead] + track.rights[ahead] * off
	var to := target - c.global_position
	var ang := atan2(to.dot(c.global_basis.x), to.dot(-c.global_basis.z))   # same as ai_driver.gd
	var lim := clampf(8.0 / v, 0.08, 0.5)
	c.set("assist_on", true)
	c.set("assist_steer", clampf(ang * 2.0, -lim, lim))


func _process(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	_grade_t -= delta
	_grade_lbl.modulate.a = clampf(_grade_t * 3.0, 0.0, 1.0)
	_gear_lbl.text = "N" if car.gear == 0 else ("R" if car.gear < 0 else str(car.gear))
	_heat_lbl.visible = engine_heat > 1.4 and not dead
	_panel.queue_redraw()


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	_panel = Control.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_lights)
	_layer.add_child(_panel)
	var font := load("res://assets/fonts/RussoOne-Regular.ttf") as Font
	_gear_lbl = _mk_label(font, 96, Color.WHITE)
	_gear_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_gear_lbl.position = Vector2(-60, -250)
	_gear_lbl.size = Vector2(120, 110)
	_grade_lbl = _mk_label(font, 44, Color.WHITE)
	_grade_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_grade_lbl.position = Vector2(-400, 210)
	_grade_lbl.size = Vector2(800, 60)
	_heat_lbl = _mk_label(font, 30, Color("#ff4a2a"))
	_heat_lbl.text = "MOTORE IN ROSSO · CAMBIA!"
	_heat_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_heat_lbl.position = Vector2(-400, 270)
	_heat_lbl.size = Vector2(800, 44)


func _mk_label(font: Font, size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(l)
	return l


## Shift-light bar: 10 LEDs filling with the revs, the green band marked, all flash at the top.
func _draw_lights() -> void:
	var vp := _panel.get_viewport_rect().size
	var n := 10
	var w := 46.0
	var gap := 10.0
	var total := n * w + (n - 1) * gap
	var x0 := (vp.x - total) * 0.5
	var y := vp.y - 300.0
	var r: float = car.rpm / car.redline
	var band := _band()
	var lo := 0.55
	var flash: bool = r > float(band[0]) and int(Time.get_ticks_msec() / 70) % 2 == 0
	for k in n:
		var at := lo + (1.0 - lo) * float(k + 1) / n
		var b0 := float(band[0])
		var col := Color("#3cff6e") if at < b0 - 0.06 else (Color("#ffd400") if at < b0 else Color("#ff2a2a"))
		var on := r >= at - (1.0 - lo) / n * 0.5
		if flash:
			col = Color("#19e3ff")
			on = true
		var rect := Rect2(x0 + k * (w + gap), y, w, 22)
		_panel.draw_rect(rect, Color(0.05, 0.05, 0.07, 0.85))
		if on:
			_panel.draw_rect(rect.grow(-3), col)
	# heat bar
	if engine_heat > 0.05:
		var hb := Rect2(x0, y + 32, total * clampf(engine_heat / 3.0, 0.0, 1.0), 6)
		_panel.draw_rect(hb, Color("#ff4a2a"))
