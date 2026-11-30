extends CanvasLayer
## ULA HUD, street style: cash + RISPETTO + heat (spray cans) + clock top right; round minimap
## (real roads, places, tags, cops, mission target) bottom left with health; street / zone
## name when it changes; speed, car and radio station in a car; toasts, big titles (BECCATO,
## MISSIONE COMPIUTA), what people say, the E / F prompts. M opens the big map.

const F_SIGN := "res://assets/fonts/ula/Bungee-Regular.ttf"
const F_HAND := "res://assets/fonts/ula/PermanentMarker-Regular.ttf"
const F_TAG := "res://assets/fonts/ula/SedgwickAveDisplay-Regular.ttf"
const PINK := Color("#ff2a6a")
const YEL := Color("#ffd23f")
const CYAN := Color("#25c8ff")
const INK := Color("#0b0a0f")
const PAPER := Color("#f4f1e8")

var game: Node3D
var _root: Control
var _money: Label
var _respect: Label
var _clock: Label
var _heat: Control
var _map: Control
var _street: Label
var _street_t := 0.0
var _last_street := ""
var _zone: Label
var _zone_t := 0.0
var _last_zone := ""
var _speed: Label
var _carname: Label
var _station: Label
var _prompt: Label
var _talk: Label
var _talk_t := 0.0
var _big: Label
var _big_sub: Label
var _big_t := 0.0
var _toasts: VBoxContainer
var _mission: Label
var _health: ProgressBar
var _bigmap: Control
var _fonts := {}
var _flash := 0.0


func start() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	# top right: money, respect, clock, heat
	var tr := VBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.position = Vector2(-360, 22)
	tr.size = Vector2(330, 160)
	tr.alignment = BoxContainer.ALIGNMENT_BEGIN
	tr.add_theme_constant_override("separation", -4)
	_root.add_child(tr)
	_clock = _label(F_SIGN, 22, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	tr.add_child(_clock)
	_money = _label(F_SIGN, 40, Color("#7dff6a"), HORIZONTAL_ALIGNMENT_RIGHT)
	tr.add_child(_money)
	_respect = _label(F_HAND, 26, YEL, HORIZONTAL_ALIGNMENT_RIGHT)
	tr.add_child(_respect)
	_heat = HeatBar.new()
	_heat.hud = self
	_heat.custom_minimum_size = Vector2(330, 46)
	tr.add_child(_heat)
	# minimap bottom left
	_map = MiniMap.new()
	_map.hud = self
	_map.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_map.position = Vector2(26, -276)
	_map.size = Vector2(250, 250)
	_root.add_child(_map)
	_health = ProgressBar.new()
	_health.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_health.position = Vector2(46, -18)
	_health.size = Vector2(210, 10)
	_health.show_percentage = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#7dff6a")
	_health.add_theme_stylebox_override("fill", sb)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	_health.add_theme_stylebox_override("background", bg)
	_root.add_child(_health)
	# street name (bottom right, GTA-like)
	_street = _label(F_TAG, 46, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	_street.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_street.position = Vector2(-940, -190)
	_street.size = Vector2(900, 60)
	_root.add_child(_street)
	_zone = _label(F_TAG, 64, YEL, HORIZONTAL_ALIGNMENT_RIGHT)
	_zone.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_zone.position = Vector2(-940, -270)
	_zone.size = Vector2(900, 80)
	_root.add_child(_zone)
	# car info bottom right
	_speed = _label(F_SIGN, 54, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	_speed.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed.position = Vector2(-420, -118)
	_speed.size = Vector2(390, 64)
	_root.add_child(_speed)
	_carname = _label(F_HAND, 22, YEL, HORIZONTAL_ALIGNMENT_RIGHT)
	_carname.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_carname.position = Vector2(-620, -60)
	_carname.size = Vector2(590, 30)
	_root.add_child(_carname)
	_station = _label(F_SIGN, 24, CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	_station.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_station.position = Vector2(-400, 18)
	_station.size = Vector2(800, 34)
	_root.add_child(_station)
	# mission objective (top left)
	_mission = _label(F_HAND, 26, PAPER, HORIZONTAL_ALIGNMENT_LEFT)
	_mission.position = Vector2(28, 24)
	_mission.size = Vector2(760, 120)
	_mission.autowrap_mode = TextServer.AUTOWRAP_WORD
	_root.add_child(_mission)
	# toasts (left, under the mission)
	_toasts = VBoxContainer.new()
	_toasts.position = Vector2(28, 150)
	_toasts.size = Vector2(620, 300)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toasts)
	# prompt + talk (bottom centre)
	_prompt = _label(F_SIGN, 24, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.position = Vector2(-600, -150)
	_prompt.size = Vector2(1200, 34)
	_root.add_child(_prompt)
	_talk = _label(F_HAND, 32, YEL, HORIZONTAL_ALIGNMENT_CENTER)
	_talk.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_talk.position = Vector2(-700, -230)
	_talk.size = Vector2(1400, 60)
	_talk.autowrap_mode = TextServer.AUTOWRAP_WORD
	_root.add_child(_talk)
	# big title
	_big = _label(F_TAG, 120, PINK, HORIZONTAL_ALIGNMENT_CENTER)
	_big.set_anchors_preset(Control.PRESET_CENTER)
	_big.position = Vector2(-800, -170)
	_big.size = Vector2(1600, 150)
	_root.add_child(_big)
	_big_sub = _label(F_HAND, 30, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_big_sub.set_anchors_preset(Control.PRESET_CENTER)
	_big_sub.position = Vector2(-700, -10)
	_big_sub.size = Vector2(1400, 50)
	_root.add_child(_big_sub)
	_bigmap = BigMap.new()
	_bigmap.hud = self
	_bigmap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bigmap.visible = false
	_root.add_child(_bigmap)
	game.notify.connect(_on_notify)


func font(path: String) -> Font:
	if not _fonts.has(path):
		_fonts[path] = load(path) if ResourceLoader.exists(path) else ThemeDB.fallback_font
	return _fonts[path]


func _label(f: String, size: int, col: Color, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font(f))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", maxi(6, size / 6))
	l.add_theme_color_override("font_outline_color", INK)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _on_notify(text: String, kind: String) -> void:
	match kind:
		"big":
			var parts := text.split("|")
			_big.text = parts[0]
			_big_sub.text = parts[1] if parts.size() > 1 else ""
			_big_t = 4.0
		"talk":
			_talk.text = "“%s”" % text
			_talk_t = 4.5
		_:
			var col := PAPER
			match kind:
				"money": col = Color("#7dff6a")
				"respect": col = YEL
				"crime": col = PINK
				"mission": col = CYAN
			var l := _label(F_SIGN, 22, col, HORIZONTAL_ALIGNMENT_LEFT)
			l.text = text
			_toasts.add_child(l)
			var tw := create_tween()
			tw.tween_interval(3.5)
			tw.tween_property(l, "modulate:a", 0.0, 0.6)
			tw.tween_callback(l.queue_free)
			while _toasts.get_child_count() > 5:
				_toasts.get_child(0).queue_free()
				_toasts.remove_child(_toasts.get_child(0))


func mission_text(t: String) -> void:
	_mission.text = t


func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_flash += delta
	var h := int(game.clock)
	var mnt := int((game.clock - h) * 60.0)
	_clock.text = "%02d:%02d" % [h, mnt]
	_money.text = "€%d" % game.money
	_respect.text = "RISPETTO %d" % game.respect
	_health.value = game.player.health
	var pp: Vector3 = game.player_pos()
	# street / zone name when it changes
	var st: String = game.ow.world.street_name_at(pp.x, pp.z)
	if st != "" and st != _last_street:
		_last_street = st
		_street.text = st
		_street_t = 3.5
	var zn := zone_at(pp)
	if zn != _last_zone:
		_last_zone = zn
		_zone.text = zn
		_zone_t = 4.0
	_zone_t -= delta
	_zone.modulate.a = clampf(_zone_t, 0.0, 1.0)
	_street_t -= delta
	_street.modulate.a = clampf(_street_t, 0.0, 1.0)
	# car
	if game.car:
		_speed.text = "%d km/h" % int(game.car.linear_velocity.length() * 3.6)
		_carname.text = str(game.car.get_meta("label", ""))
	else:
		_speed.text = ""
		_carname.text = ""
	var radio: Node = game.sys("radio")
	_station.text = radio.now_text() if radio and radio.has_method("now_text") else ""
	# prompts
	var pr := ""
	if game.car == null:
		var c: RigidBody3D = game.nearest_car(game.player.global_position)
		if c:
			pr = "F  Sali · %s" % str(c.get_meta("label", "auto"))
		for s in ["tags", "places", "missions"]:
			var sysn: Node = game.sys(s)
			if sysn and sysn.has_method("prompt") and sysn.prompt() != "":
				pr = sysn.prompt()
	elif game.car.linear_velocity.length() < 9.0:
		pr = ""
	var pol: Node = game.sys("police")
	if pol and pol.bust_progress() > 0.05:
		pr = "LA LOCALE TI STA FERMANDO…"
	_prompt.text = pr
	_talk_t -= delta
	_talk.modulate.a = clampf(_talk_t, 0.0, 1.0)
	_big_t -= delta
	_big.modulate.a = clampf(_big_t, 0.0, 1.0)
	_big_sub.modulate.a = _big.modulate.a
	if Input.is_action_just_pressed("map"):
		_bigmap.visible = not _bigmap.visible
	_map.queue_redraw()
	_heat.queue_redraw()
	if _bigmap.visible:
		_bigmap.queue_redraw()


## Neighbourhoods of the map (rough, by position; Piazza San Paolo = origin).
static func zone_at(p: Vector3) -> String:
	var x := p.x
	var z := p.z
	if Vector2(x, z).length() < 330.0:
		return "LE ALTE · SAN PAOLO"
	if x < -650.0 and z < -350.0:
		return "MONTECCHIO CENTRO"
	if z > 650.0:
		return "BRETELLA"
	if x > 380.0:
		return "ZONA INDUSTRIALE"
	if z < -350.0:
		return "VIALE TRIESTE"
	if x < -250.0:
		return "VIALE EUROPA"
	return "LE ALTE"


## Blips: [world pos, colour, kind] gathered from the systems.
func blips() -> Array:
	var out: Array = []
	var pl: Node = game.sys("places")
	if pl:
		for q: Dictionary in pl.places:
			out.append([Vector2(q.ax, q.az), Color(pl.look_of(q.category)[2]), "place", q])
	var tg: Node = game.sys("tags")
	if tg and tg.has_method("blips"):
		out.append_array(tg.blips())
	var ms: Node = game.sys("missions")
	if ms and ms.has_method("blips"):
		out.append_array(ms.blips())
	var pol: Node = game.sys("police")
	if pol:
		for c in pol.cars:
			if is_instance_valid(c):
				var on := int(_flash * 4.0) % 2 == 0
				out.append([Vector2(c.global_position.x, c.global_position.z), Color("#2a5bff") if on else Color("#ff2a2a"), "cop"])
	return out


class HeatBar extends Control:
	var hud: CanvasLayer
	func _draw() -> void:
		var pol: Node = hud.game.sys("police")
		var lvl: int = pol.level if pol else 0
		for i in 5:
			var x := size.x - 30.0 - (4 - i) * 46.0
			var on := i < lvl
			var col := Color("#ff2a6a") if on else Color(1, 1, 1, 0.18)
			if on and pol and pol._seen_now and int(hud._flash * 5.0) % 2 == 0:
				col = Color("#2a5bff")
			# spray can glyph
			draw_rect(Rect2(x - 9, 12, 18, 28), col)
			draw_rect(Rect2(x - 5, 6, 10, 6), col.darkened(0.3))
			draw_rect(Rect2(x - 9, 20, 18, 4), Color(0, 0, 0, 0.35))


class MiniMap extends Control:
	var hud: CanvasLayer
	const RANGE := 170.0       ## metres from centre to edge

	## Segment a-b (relative to the centre) clipped to the circle of radius r.
	static func _clip(a: Vector2, b: Vector2, r: float) -> PackedVector2Array:
		var ia := a.length() <= r
		var ib := b.length() <= r
		if ia and ib:
			return PackedVector2Array([a, b])
		var d := b - a
		var A := d.dot(d)
		if A < 0.0001:
			return PackedVector2Array()
		var B := 2.0 * a.dot(d)
		var C := a.dot(a) - r * r
		var disc := B * B - 4.0 * A * C
		if disc < 0.0:
			return PackedVector2Array()
		var sq := sqrt(disc)
		var t0 := clampf((-B - sq) / (2.0 * A), 0.0, 1.0)
		var t1 := clampf((-B + sq) / (2.0 * A), 0.0, 1.0)
		if t1 <= t0:
			return PackedVector2Array()
		return PackedVector2Array([a + d * t0, a + d * t1])
	func _draw() -> void:
		var g: Node3D = hud.game
		var c := size * 0.5
		var r := size.x * 0.5
		draw_circle(c, r + 4, Color("#0b0a0f"))
		draw_circle(c, r, Color("#1b1a22"))
		var pp: Vector3 = g.player_pos()
		var p2 := Vector2(pp.x, pp.z)
		var cam: Camera3D = g.current_camera()
		var fwd := -cam.global_basis.z
		var yaw := atan2(fwd.x, -fwd.z)   # rotate so the view is up
		var k := r / RANGE
		var xf := func(w: Vector2) -> Vector2:
			return c + (w - p2).rotated(-yaw) * k
		for road in g.ow.world.roads:
			if road.dead or road.water or road.pts.size() < 2:
				continue
			if road.pts[0].distance_to(p2) > RANGE * 2.2 and road.pts[road.pts.size() - 1].distance_to(p2) > RANGE * 2.2:
				continue
			var col := Color("#55525e") if road.drivable else Color("#3a3842")
			if road.rank >= 4:
				col = Color("#8c8796")
			var wdt := maxf(1.5, road.width * k * 0.8)
			var prev: Vector2 = xf.call(road.pts[0])
			for qi in range(1, road.pts.size()):
				var cur: Vector2 = xf.call(road.pts[qi])
				var seg := _clip(prev - c, cur - c, r - 2.0)
				if seg.size() == 2:
					draw_line(c + seg[0], c + seg[1], col, wdt)
				prev = cur
		for b: Array in hud.blips():
			var s: Vector2 = xf.call(b[0])
			var d := s - c
			var kind: String = b[2]
			if d.length() > r - 6:
				if kind in ["mission", "cop"]:
					s = c + d.normalized() * (r - 6)
				else:
					continue
			match kind:
				"place":
					draw_circle(s, 3.2, b[1])
				"tag":
					draw_rect(Rect2(s - Vector2(3, 5), Vector2(6, 10)), b[1])
				"mission":
					draw_circle(s, 7.5, Color("#0b0a0f"))
					draw_circle(s, 5.5, b[1])
				"cop":
					draw_circle(s, 5.0, b[1])
		# player arrow
		var a := [c + Vector2(0, -9), c + Vector2(6, 7), c + Vector2(0, 3), c + Vector2(-6, 7)]
		draw_colored_polygon(PackedVector2Array(a), Color("#ff2a6a"))
		draw_arc(c, r, 0, TAU, 64, Color("#ff2a6a"), 3.0)
		draw_string(hud.font(hud.F_SIGN), c + Vector2(-6, -r + 18), "N".substr(0, 0), HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color.WHITE)


class BigMap extends Control:
	var hud: CanvasLayer
	func _draw() -> void:
		var g: Node3D = hud.game
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.035, 0.06, 0.94))
		var b: Rect2 = g.ow.bounds
		var s := minf(size.x / b.size.x, size.y / b.size.y) * 0.92
		var off := size * 0.5 - b.get_center() * s
		for road in g.ow.world.roads:
			if road.dead or road.water or road.pts.size() < 2:
				continue
			var pts := PackedVector2Array()
			for q in road.pts:
				pts.append(off + q * s)
			draw_polyline(pts, Color("#8c8796") if road.rank >= 4 else Color("#4a4752"), maxf(1.0, road.width * s * 0.6))
		var f: Font = hud.font(hud.F_SIGN)
		for bl: Array in hud.blips():
			var p: Vector2 = off + bl[0] * s
			match bl[2]:
				"place":
					draw_circle(p, 4.0, bl[1])
					var q: Dictionary = bl[3]
					if q.category in ["bar", "kebab", "pizza", "park", "church", "civic", "industry", "sport", "ethnic_grocery", "fastfood"]:
						draw_string(f, p + Vector2(6, 4), str(q.gta_name), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))
				"tag":
					draw_rect(Rect2(p - Vector2(3, 5), Vector2(6, 10)), bl[1])
				"mission":
					draw_circle(p, 8.0, bl[1])
				"cop":
					draw_circle(p, 5.0, bl[1])
		var pp: Vector3 = g.player_pos()
		draw_circle(off + Vector2(pp.x, pp.z) * s, 8.0, Color("#ff2a6a"))
		draw_string(hud.font(hud.F_TAG), Vector2(40, 70), "LE ALTE", HORIZONTAL_ALIGNMENT_LEFT, -1, 56, Color("#ffd23f"))
		draw_string(f, Vector2(44, 104), "M per chiudere · mappa © OpenStreetMap contributors", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.6))
