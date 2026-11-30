extends Node3D
## The tuner shop at night: an industrial hall (steel I-beam columns, roof trusses, corrugated
## walls, sealed concrete floor with wet patches) lit by hanging strip lights and neon tubes.
## In the showcase views the car creeps forward down the centre bay, wheels turning, while the
## camera slowly orbits it; at the end of the bay the picture blinks and the car rolls in again.
## In the tuning views the car brakes to a stop and focus(part) swings to the area being tuned
## (all focus targets are relative to the car).

const CarVisual := preload("res://scripts/car/car_visual.gd")
const CarStats := preload("res://scripts/car/car_stats.gd")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const LATIN := preload("res://assets/fonts/Michroma-Regular.ttf")
const FLOOR_SH := preload("res://shaders/garage_floor.gdshader")
const CORR_SH := preload("res://shaders/corrugated.gdshader")
const HAZARD_SH := preload("res://shaders/hazard.gdshader")
const FAN_SH := preload("res://shaders/fan.gdshader")
const EngineAudio := preload("res://scripts/audio/engine_audio.gd")

const HALL_X := 10.0          ## half width
const HALL_Z := 18.0          ## half length
const HALL_H := 8.0
const ROLL_FROM := 7.5        ## car z where a showcase pass starts...
const ROLL_TO := -7.5         ## ...and where it blinks back
const ROLL_SPEED := 0.55      ## m/s, walking pace
const COLUMNS_Z := [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0]

var visual: Node3D
var camera: Camera3D
var auto_spin := true          ## showcase mode: car rolls, camera orbits
var cinematic := false         ## camera driven from outside (tools/trailer), no orbit/clamp

var _yaw := 2.35
var _pitch := 0.12
var _dist := 6.4
var _target := Vector3(0, 0.6, 0)
var _goal := {"yaw": 2.35, "pitch": 0.12, "dist": 6.4, "target": Vector3(0, 0.6, 0)}
var _view := "default"
var _drag := false
var _idle := 0.0

var _car_z := 0.0
var _speed := 0.0
var _bob := 0.0
var _fade: ColorRect
var _blink := -1.0             ## >= 0 while blinking back to the start of the bay
var _key: SpotLight3D          ## overhead light that follows the car
var _flicker: Array = []       ## [OmniLight3D, MeshInstance3D material, base energy]
var _fans: Array[Node3D] = []
var _beacon: Node3D
var _engine: Node3D            ## idle engine of the car on show (2D, quiet under the music)
var _engine_char := ""
var _rev := 0.0                ## s of throttle blip left
var _rev_q := 0                ## queued blips
var _rpm := 900.0

## Camera yaw 0 looks from +Z (behind the car: the car's nose points to -Z).
const FOCUS := {
	"default": {"yaw": 2.35, "pitch": 0.14, "dist": 6.6, "target": Vector3(0, 0.55, 0)},
	"front": {"yaw": 2.75, "pitch": 0.08, "dist": 4.6, "target": Vector3(0, 0.45, -1.3)},
	"rear": {"yaw": 0.5, "pitch": 0.16, "dist": 4.8, "target": Vector3(0, 0.6, 1.4)},
	"side": {"yaw": 1.57, "pitch": 0.05, "dist": 5.8, "target": Vector3(0, 0.45, 0)},
	"wheel": {"yaw": 1.95, "pitch": 0.02, "dist": 2.6, "target": Vector3(0.8, 0.32, -1.3)},
	"top": {"yaw": 2.25, "pitch": 0.55, "dist": 6.0, "target": Vector3(0, 0.8, 0)},
	"under": {"yaw": 2.15, "pitch": -0.02, "dist": 4.6, "target": Vector3(0, 0.15, 0)},
	"engine": {"yaw": 2.85, "pitch": 0.35, "dist": 4.2, "target": Vector3(0, 0.8, -1.2)},
	"hero": {"yaw": 2.75, "pitch": 0.03, "dist": 5.4, "target": Vector3(0, 0.5, -0.3)},
	"glass": {"yaw": 2.95, "pitch": 0.3, "dist": 4.3, "target": Vector3(0, 0.95, -0.4)},
	"lights": {"yaw": 2.62, "pitch": 0.04, "dist": 4.6, "target": Vector3(0, 0.5, -1.5)},
	"tail": {"yaw": 0.38, "pitch": 0.1, "dist": 4.6, "target": Vector3(0, 0.7, 1.4)},
	"stance": {"yaw": 2.72, "pitch": 0.0, "dist": 3.9, "target": Vector3(0.55, 0.38, -1.1)},
	"widebody": {"yaw": 0.95, "pitch": 0.1, "dist": 5.2, "target": Vector3(0.4, 0.5, 0.6)},
	"sticker": {"yaw": 1.72, "pitch": 0.08, "dist": 4.8, "target": Vector3(0, 0.6, 0.5)},
	"smoke": {"yaw": 0.55, "pitch": 0.08, "dist": 4.4, "target": Vector3(0.4, 0.4, 1.4)},
}
## Views where the headlights are switched on (pop-up lamps rise).
const LIGHTS_ON := ["lights", "front"]
const SHOWCASE := ["default", "hero"]


func _ready() -> void:
	_build_env()
	_build_shell()
	_build_structure()
	_build_lights()
	_build_signs()
	_build_props()
	_build_dust()
	visual = CarVisual.new()
	visual.position = Vector3(0, 0.0, 0)
	add_child(visual)
	camera = Camera3D.new()
	camera.fov = 42.0
	camera.near = 0.05
	add_child(camera)
	camera.make_current()
	var fl := CanvasLayer.new()
	fl.layer = -1                  # over the 3D, under the menus
	add_child(fl)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fl.add_child(_fade)
	_car_z = 2.0
	focus("default", true)


func show_car(cfg: Dictionary) -> void:
	var changed: bool = cfg.get("car", "") != visual.get("config").get("car", "")
	visual.set_config(cfg)
	var ch := str(CarStats.CARS.get(cfg.get("car", ""), {}).get("engine", "i4"))
	var game := get_node_or_null("/root/Game")
	if game:
		ch = game.engine_sound(ch)
	if _engine == null:
		_engine = EngineAudio.new()
		_engine.name = "IdleEngine"
		add_child(_engine)
	if ch != _engine_char:
		_engine_char = ch
		_engine.setup(false, ch)
		_engine.set("master", 0.35)
	if changed:
		rev(2)


## Throttle blips (car changed, part bought).
func rev(times := 1) -> void:
	_rev_q = maxi(_rev_q, times)


## Puff of tyre smoke from the rear wheels (smoke colour preview).
func preview_smoke() -> void:
	visual.call("preview_smoke", 1.6)


func focus(name: String, instant := false) -> void:
	_view = name
	_goal = FOCUS.get(name, FOCUS["default"]).duplicate()
	auto_spin = name in SHOWCASE
	if visual:
		visual.set("lights_on", name in LIGHTS_ON)
	if instant:
		_yaw = _goal["yaw"]
		_pitch = _goal["pitch"]
		_dist = _goal["dist"]
		_target = _goal["target"]


func _process(delta: float) -> void:
	_idle += delta
	_update_car(delta)
	_update_fx(delta)
	if cinematic:
		return
	var k := 1.0 - exp(-delta * 3.5)
	if not _drag:
		if _view == "default":
			_goal["yaw"] = float(_goal["yaw"]) + delta * 0.11      # slow orbit: shows every side
		elif _view == "hero":
			_goal["yaw"] = FOCUS["hero"]["yaw"] + 0.25 * sin(_idle * 0.15)
		_yaw = lerp_angle(_yaw, _goal["yaw"], k)
		_pitch = lerpf(_pitch, _goal["pitch"], k)
	_dist = lerpf(_dist, _goal["dist"], k)
	_target = _target.lerp(_goal["target"], k)
	var car_pos := Vector3(0, 0, _car_z)
	var aim := car_pos + _target
	var off := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _dist
	var cam := aim + off + Vector3(0, 0.02 * sin(_idle * 0.7), 0)
	cam.x = clampf(cam.x, -HALL_X + 0.6, HALL_X - 0.6)
	cam.z = clampf(cam.z, -HALL_Z + 0.6, HALL_Z - 0.6)
	cam.y = clampf(cam.y, 0.12, HALL_H - 0.8)
	camera.global_position = cam
	camera.look_at(aim, Vector3.UP)


## Showcase roll: ease up to walking pace, blink back at the end of the bay; brake in the
## tuning views. Wheels turn with the distance, the body squats/dives a touch.
func _update_car(delta: float) -> void:
	var want := ROLL_SPEED if auto_spin else 0.0
	var prev := _speed
	_speed = move_toward(_speed, want, delta * (0.35 if want > _speed else 0.9))
	var acc := (_speed - prev) / maxf(delta, 0.0001)
	_car_z -= _speed * delta
	if _blink < 0.0 and _car_z < ROLL_TO:
		_blink = 0.0
	if _blink >= 0.0:
		_blink += delta
		var t := _blink / 0.9
		_fade.color.a = clampf(1.0 - absf(t * 2.0 - 1.0), 0.0, 1.0) * 1.15
		if t >= 0.5 and _car_z < ROLL_TO + 1.0:
			_car_z = ROLL_FROM
			_target = _goal["target"]
		if t >= 1.0:
			_blink = -1.0
			_fade.color.a = 0.0
	elif not auto_spin:
		# tuning views: keep the car well inside the hall
		_car_z = clampf(_car_z, ROLL_TO + 1.0, ROLL_FROM)
	var r: float = visual.get("wheel_radius")
	visual.set("showroom_spin", float(visual.get("showroom_spin")) + _speed / maxf(r, 0.2) * delta)
	visual.set("showroom_steer", 0.04 * sin(_idle * 0.21) * clampf(_speed / ROLL_SPEED, 0.0, 1.0))
	_bob = lerpf(_bob, clampf(-acc * 0.03, -0.02, 0.02), 1.0 - exp(-delta * 4.0))
	visual.position = Vector3(0, 0.0, _car_z)
	visual.rotation.x = _bob
	if _key:
		_key.global_position = Vector3(0, HALL_H - 1.2, _car_z)


func _update_engine(delta: float) -> void:
	if _engine == null:
		return
	if _rev <= 0.0 and _rev_q > 0:
		_rev_q -= 1
		_rev = 0.32
	var thr := 0.0
	if _rev > 0.0:
		_rev -= delta
		thr = 1.0
	else:
		thr = 0.12 * clampf(_speed / ROLL_SPEED, 0.0, 1.0)
	var target := 900.0 + thr * 5200.0
	_rpm = lerpf(_rpm, target, 1.0 - exp(-delta * (9.0 if target > _rpm else 3.5)))
	_engine.call("update", delta, _rpm, thr, 0.0, false)


func _update_fx(delta: float) -> void:
	_update_engine(delta)
	for f in _flicker:
		var l: Light3D = f[0]
		var m: StandardMaterial3D = f[1]
		var on := 1.0
		var n := sin(_idle * 23.0) * sin(_idle * 7.3 + 1.0) * sin(_idle * 1.7)
		if n > 0.55:
			on = 0.1
		l.light_energy = float(f[2]) * on
		m.emission_energy_multiplier = float(f[3]) * on
	for fan in _fans:
		fan.rotate_object_local(Vector3.FORWARD, delta * 2.2)
	if _beacon:
		_beacon.rotation.y += delta * 4.0


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_goal["dist"] = clampf(_goal["dist"] - 0.3, 2.4, 8.5)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_goal["dist"] = clampf(_goal["dist"] + 0.3, 2.4, 8.5)
	elif ev is InputEventMouseMotion and _drag:
		var mm := ev as InputEventMouseMotion
		_yaw -= mm.relative.x * 0.006
		_pitch = clampf(_pitch + mm.relative.y * 0.004, -0.05, 0.9)
		_goal["yaw"] = _yaw
		_goal["pitch"] = _pitch


# --------------------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------------------

func _emit(c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m


func _std(c: Color, r: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	return m


func _sh(sh: Shader, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, mat: Material, parent: Node = self, segs := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _omni(c: Color, e: float, rng: float, pos: Vector3) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = e
	l.omni_range = rng
	l.position = pos
	add_child(l)
	return l


## Neon tube with its own light. axis: size of the tube.
func _tube(size: Vector3, pos: Vector3, c: Color, energy := 7.0, light := 1.3, flicker := false) -> void:
	var m := _emit(c, energy)
	_box(size, pos, m)
	var l := _omni(c, light, 6.5, pos)
	l.shadow_enabled = false
	if flicker:
		_flicker.append([l, m, light, energy])


func _label(text: String, font: Font, size: int, col: Color, pos: Vector3, rot := Vector3.ZERO, px := 0.006) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.position = pos
	l.rotation = rot
	l.shaded = false
	l.double_sided = false
	add_child(l)
	return l


# --------------------------------------------------------------------------------------
# Build
# --------------------------------------------------------------------------------------

func _build_env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.008, 0.009, 0.014)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.31, 0.38)
	env.ambient_light_energy = 1.0   # Compatibility renderer: no SSIL/SSR, so more fill
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.5
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssr_enabled = true
	env.ssr_max_steps = 128
	env.ssao_enabled = true
	env.ssao_intensity = 2.2
	env.ssil_enabled = true
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.018
	env.volumetric_fog_albedo = Color(0.75, 0.78, 0.9)
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.08
	# A sky in the room colours so the paint has something to reflect.
	var sky := Sky.new()
	var pm := ProceduralSkyMaterial.new()
	pm.sky_top_color = Color(0.05, 0.06, 0.1)
	pm.sky_horizon_color = Color(0.25, 0.12, 0.3)
	pm.ground_horizon_color = Color(0.05, 0.2, 0.25)
	pm.ground_bottom_color = Color(0.01, 0.01, 0.02)
	pm.sky_energy_multiplier = 1.6
	sky.sky_material = pm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)


## Floor, walls (block base + corrugated sheet), roof, roller doors at both ends.
func _build_shell() -> void:
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(HALL_X * 2.0, HALL_Z * 2.0)
	floor_mi.mesh = pm
	floor_mi.material_override = _sh(FLOOR_SH)
	add_child(floor_mi)
	var block := _std(Color(0.11, 0.11, 0.12), 0.85)
	var w := HALL_X
	var l := HALL_Z
	for s in [-1.0, 1.0]:
		# block base + corrugated upper wall (long sides)
		_box(Vector3(0.4, 1.4, l * 2.0), Vector3(s * (w + 0.2), 0.7, 0), block)
		var cw := _box(Vector3(0.1, HALL_H - 1.4, l * 2.0), Vector3(s * (w + 0.1), 1.4 + (HALL_H - 1.4) * 0.5, 0),
			_sh(CORR_SH, {"ribs": 90.0, "tint": Color(0.13, 0.14, 0.16)}))
		cw.rotation.y = 0.0
		# end walls
		_box(Vector3(w * 2.0, HALL_H, 0.3), Vector3(0, HALL_H * 0.5, s * (l + 0.15)),
			_sh(CORR_SH, {"ribs": 50.0, "tint": Color(0.12, 0.12, 0.14)}))
	# roof: dark corrugated, seen between the trusses
	var roof := _box(Vector3(w * 2.0, 0.2, l * 2.0), Vector3(0, HALL_H + 0.6, 0),
		_sh(CORR_SH, {"ribs": 60.0, "tint": Color(0.06, 0.06, 0.07), "grime": 0.2}))
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Roller door at the far end (nose side), half a metre open: sodium light leaks in.
	var dz := -l + 0.1
	var door := _box(Vector3(7.0, 4.4, 0.14), Vector3(0, 0.75 + 2.2, dz),
		_sh(CORR_SH, {"ribs": 28.0, "horizontal": true, "tint": Color(0.3, 0.31, 0.33), "grime": 0.9}))
	door.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var haz := _sh(HAZARD_SH)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.35, 5.4, 0.35), Vector3(s * 3.7, 2.7, dz + 0.1), haz)
	_box(Vector3(7.8, 0.6, 0.6), Vector3(0, 5.5, dz + 0.2), _std(Color(0.1, 0.1, 0.11), 0.4, 0.8))
	var leak_m := _emit(Color(1.0, 0.55, 0.2), 4.0)
	_box(Vector3(7.0, 0.74, 0.02), Vector3(0, 0.37, dz - 0.2), leak_m)
	var leak := SpotLight3D.new()
	leak.light_color = Color(1.0, 0.58, 0.25)
	leak.light_energy = 9.0
	leak.spot_range = 16.0
	leak.spot_angle = 50.0
	leak.light_volumetric_fog_energy = 3.0
	leak.position = Vector3(0, 0.4, dz - 0.6)
	add_child(leak)
	leak.look_at(Vector3(0, 0.0, dz + 6.0), Vector3.UP)
	# Rotating amber beacon above the door.
	_beacon = Node3D.new()
	_beacon.position = Vector3(3.2, 5.95, dz + 0.4)
	add_child(_beacon)
	_cyl(0.12, 0.22, Vector3.ZERO, _emit(Color(1.0, 0.5, 0.05), 3.0), _beacon)
	var bl := SpotLight3D.new()
	bl.light_color = Color(1.0, 0.5, 0.1)
	bl.light_energy = 6.0
	bl.spot_range = 12.0
	bl.spot_angle = 22.0
	bl.rotation.x = -0.2
	_beacon.add_child(bl)
	# Floor markings: yellow bay lines, hazard strip at the door, painted bay number.
	var paint := _std(Color(0.85, 0.65, 0.05), 0.5)
	for s in [-1.0, 1.0]:
		var z := -l + 3.0
		while z < l - 2.0:
			_box(Vector3(0.12, 0.004, 1.6), Vector3(s * 2.1, 0.002, z), paint)
			z += 2.6
	_box(Vector3(7.0, 0.004, 0.5), Vector3(0, 0.003, dz + 0.8), haz)
	_label("01", LATIN, 400, Color(0.85, 0.65, 0.05, 0.55), Vector3(0, 0.01, 11.5), Vector3(-PI * 0.5, 0, 0), 0.006)
	_label("PIT", LATIN, 200, Color(0.85, 0.65, 0.05, 0.45), Vector3(0, 0.01, -11.5), Vector3(-PI * 0.5, PI, 0), 0.006)


## Steel I-beam columns, roof trusses, pipes along the walls, hazard-striped column bases.
func _build_structure() -> void:
	var steel := _std(Color(0.16, 0.17, 0.19), 0.45, 0.85)
	var haz := _sh(HAZARD_SH)
	for z in COLUMNS_Z:
		for s in [-1.0, 1.0]:
			var x: float = s * (HALL_X - 0.45)
			# I-beam: web + two flanges
			_box(Vector3(0.06, HALL_H, 0.36), Vector3(x, HALL_H * 0.5, z), steel)
			_box(Vector3(0.4, HALL_H, 0.05), Vector3(x, HALL_H * 0.5, z - 0.18), steel)
			_box(Vector3(0.4, HALL_H, 0.05), Vector3(x, HALL_H * 0.5, z + 0.18), steel)
			_box(Vector3(0.46, 1.0, 0.46), Vector3(x, 0.5, z), haz)
		# truss: top + bottom chords, verticals and diagonals
		var y0 := HALL_H - 0.9
		var y1 := HALL_H + 0.4
		_box(Vector3(HALL_X * 2.0, 0.18, 0.18), Vector3(0, y0, z), steel)
		_box(Vector3(HALL_X * 2.0, 0.18, 0.18), Vector3(0, y1, z), steel)
		var n := 8
		for i in n + 1:
			var x := -HALL_X + HALL_X * 2.0 * float(i) / float(n)
			_box(Vector3(0.08, y1 - y0, 0.08), Vector3(x, (y0 + y1) * 0.5, z), steel)
			if i < n:
				var x2 := -HALL_X + HALL_X * 2.0 * float(i + 1) / float(n)
				var d := _box(Vector3(0.07, Vector2(x2 - x, y1 - y0).length(), 0.07), Vector3((x + x2) * 0.5, (y0 + y1) * 0.5, z), steel)
				d.rotation.z = (1.0 if i % 2 == 0 else -1.0) * atan2(x2 - x, y1 - y0)
	# purlins along the length
	for x in [-6.0, -2.0, 2.0, 6.0]:
		_box(Vector3(0.12, 0.12, HALL_Z * 2.0), Vector3(x, HALL_H + 0.45, 0), steel)
	# pipes along the walls (air line, conduit)
	var pipe_r := _std(Color(0.5, 0.06, 0.05), 0.4, 0.5)
	var pipe_g := _std(Color(0.25, 0.27, 0.28), 0.3, 0.9)
	for s in [-1.0, 1.0]:
		for p in [[5.2, 0.07, pipe_r], [5.5, 0.05, pipe_g], [2.2, 0.04, pipe_g]]:
			var c := _cyl(p[1], HALL_Z * 2.0, Vector3(s * (HALL_X - 0.2), p[0], 0), p[2], self, 10)
			c.rotation.x = PI * 0.5


## Strip lights hanging from the trusses, the key light over the car, neon tubes on the columns.
func _build_lights() -> void:
	var strip_m := _emit(Color(0.85, 0.92, 1.0), 5.0)
	var housing := _std(Color(0.08, 0.08, 0.09), 0.5, 0.7)
	var chain := _std(Color(0.2, 0.2, 0.22), 0.5, 0.9)
	var i := 0
	for z in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		for x in [-4.0, 4.0]:
			var y := HALL_H - 2.0
			_box(Vector3(0.36, 0.1, 2.6), Vector3(x, y + 0.06, z), housing)
			var m := strip_m
			var flick := i == 3
			if flick:
				m = _emit(Color(0.85, 0.92, 1.0), 5.0)
			_box(Vector3(0.26, 0.03, 2.5), Vector3(x, y, z), m)
			for dz in [-1.1, 1.1]:
				_box(Vector3(0.015, 1.1, 0.015), Vector3(x, y + 0.6, z + dz), chain)
			var l := _omni(Color(0.8, 0.88, 1.0), 1.1, 7.0, Vector3(x, y - 0.3, z))
			if flick:
				_flicker.append([l, m, 1.1, 5.0])
			i += 1
	# Key light that tracks the car: soft overhead pool for the paint.
	_key = SpotLight3D.new()
	_key.light_energy = 12.0
	_key.spot_range = 12.0
	_key.spot_angle = 34.0
	_key.rotation.x = -PI * 0.5
	_key.shadow_enabled = true
	_key.light_volumetric_fog_energy = 0.5
	add_child(_key)
	# Rim lights from the side bays.
	for s in [-1.0, 1.0]:
		var rim := SpotLight3D.new()
		rim.light_color = Color("#19e3ff") if s < 0 else Color("#ff2bb4")
		rim.light_energy = 7.0
		rim.spot_range = 18.0
		rim.spot_angle = 40.0
		rim.position = Vector3(s * 7.0, 3.2, 0.0)
		add_child(rim)
		rim.look_at(Vector3(0, 0.4, -1.0), Vector3.UP)
	# Vertical neon tubes on the inner face of the columns, alternating colours.
	var cols := [Color("#19e3ff"), Color("#ff2bb4"), Color("#c8ff1a")]
	var k := 0
	for z in COLUMNS_Z:
		for s in [-1.0, 1.0]:
			var c: Color = cols[k % 3]
			_tube(Vector3(0.06, 3.6, 0.06), Vector3(s * (HALL_X - 0.7), 3.2, z), c, 7.0, 1.2, k == 7)
			k += 1
	# Long horizontal tubes along the walls under the pipes.
	_tube(Vector3(0.06, 0.06, HALL_Z * 1.8), Vector3(-HALL_X + 0.25, 4.6, 0), Color("#ff2bb4"), 6.0, 1.6)
	_tube(Vector3(0.06, 0.06, HALL_Z * 1.8), Vector3(HALL_X - 0.25, 4.6, 0), Color("#19e3ff"), 6.0, 1.6)


func _build_signs() -> void:
	var dz := -HALL_Z + 0.35
	_label("NEON RUN  TUNE SHOP", LATIN, 120, Color("#19e3ff") * 3.0, Vector3(0, 6.6, dz))
	_tube(Vector3(8.6, 0.05, 0.05), Vector3(0, 7.1, dz), Color("#19e3ff"), 6.0, 1.0)
	_tube(Vector3(8.6, 0.05, 0.05), Vector3(0, 6.1, dz), Color("#ff2bb4"), 6.0, 1.0)
	# Back wall (behind the camera at the start of a pass).
	var bz := HALL_Z - 0.35
	_label("OFFICINA BERICA", LATIN, 120, Color("#ff2bb4") * 3.0, Vector3(0, 6.4, bz), Vector3(0, PI, 0))
	_label("APERTO  24H", LATIN, 90, Color("#c8ff1a") * 2.6, Vector3(0, 5.5, bz), Vector3(0, PI, 0))
	# Side wall signs.
	_label("DRIFT  &  GRIP", LATIN, 70, Color("#c8ff1a") * 2.4, Vector3(-HALL_X + 0.25, 6.3, 6.0), Vector3(0, PI * 0.5, 0))
	_label("VICENZA", LATIN, 110, Color("#19e3ff") * 2.6, Vector3(HALL_X - 0.25, 6.3, -6.0), Vector3(0, -PI * 0.5, 0))
	_label("VIETATO FUMARE", LATIN, 40, Color(1.0, 0.2, 0.15) * 2.0, Vector3(HALL_X - 0.25, 2.6, 6.0), Vector3(0, -PI * 0.5, 0))
	# Arrow pointing to the door.
	var arr := _label("▶ ▶ ▶", LATIN, 80, Color("#ff2bb4") * 2.2, Vector3(-HALL_X + 0.25, 3.6, -8.0), Vector3(0, PI * 0.5, 0))
	arr.modulate = Color("#ff2bb4") * 2.2


## Workshop dressing. Left: two-post lift with a second car up in the air, workbench with
## pegboard and tool chests, tyre rack. Right: vending machines, oil drums, compressor,
## a lounge sofa under a neon sign, wall fans.
func _build_props() -> void:
	var steel := _std(Color(0.2, 0.21, 0.23), 0.4, 0.85)
	var haz := _sh(HAZARD_SH, {"width": 0.08})
	# --- lift (left, front half) ---
	var lx := -6.3
	var lz := -4.5
	for s in [-1.0, 1.0]:
		_box(Vector3(0.32, 3.6, 0.42), Vector3(lx + s * 1.45, 1.8, lz), _std(Color(0.08, 0.25, 0.5), 0.4, 0.6))
		_box(Vector3(0.34, 0.6, 0.44), Vector3(lx + s * 1.45, 0.3, lz), haz)
		for dz in [-1.1, 1.1]:
			var arm := _box(Vector3(1.2, 0.08, 0.14), Vector3(lx + s * 0.85, 1.72, lz + dz), steel)
			arm.rotation.y = s * dz * 0.25
	_box(Vector3(3.1, 0.12, 0.3), Vector3(lx, 3.62, lz), steel)
	var lifted := CarVisual.new()
	add_child(lifted)
	var other := "m3e46"
	var game := get_node_or_null("/root/Game")
	var cur := str(game.get("current")) if game else ""
	for id in ["m3e46", "f8", "rs6", "huracan"]:
		if id != cur:
			other = id
			break
	lifted.set_config(CarStats.default_config(other))
	lifted.position = Vector3(lx, 1.8, lz)
	lifted.rotation.y = PI
	lifted.set("lights_on", false)
	# work lamp aimed under the lifted car
	var wl := SpotLight3D.new()
	wl.light_color = Color(1.0, 0.9, 0.7)
	wl.light_energy = 5.0
	wl.spot_range = 5.0
	wl.spot_angle = 45.0
	wl.position = Vector3(lx + 1.0, 0.4, lz + 2.4)
	add_child(wl)
	wl.look_at(Vector3(lx, 1.6, lz), Vector3.UP)
	# --- workbench + pegboard + tool chests (left, rear half) ---
	var bz := 6.0
	_box(Vector3(0.9, 0.08, 3.4), Vector3(-HALL_X + 0.65, 0.95, bz), _std(Color(0.35, 0.25, 0.15), 0.7))
	_box(Vector3(0.8, 0.9, 3.3), Vector3(-HALL_X + 0.65, 0.45, bz), _std(Color(0.1, 0.1, 0.11), 0.6, 0.5))
	var peg := _box(Vector3(0.04, 1.6, 3.4), Vector3(-HALL_X + 0.24, 2.0, bz), _std(Color(0.12, 0.12, 0.13), 0.8))
	peg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var tool_m := _std(Color(0.6, 0.62, 0.65), 0.3, 0.9)
	for i in 14:
		var t := _box(Vector3(0.03, rng.randf_range(0.15, 0.45), rng.randf_range(0.03, 0.08)),
			Vector3(-HALL_X + 0.29, rng.randf_range(1.5, 2.5), bz + rng.randf_range(-1.5, 1.5)), tool_m)
		t.rotation.x = rng.randf_range(-0.3, 0.3)
	_box(Vector3(0.12, 0.04, 2.8), Vector3(-HALL_X + 0.5, 2.85, bz), _emit(Color(1.0, 0.95, 0.85), 4.0))
	_omni(Color(1.0, 0.9, 0.75), 1.4, 4.0, Vector3(-HALL_X + 0.9, 2.6, bz))
	var chest_m := _std(Color(0.65, 0.05, 0.05), 0.3, 0.5)
	var drawer := _std(Color(0.75, 0.75, 0.78), 0.3, 0.9)
	for cz in [bz + 2.6, bz + 3.5]:
		var cx := -HALL_X + 0.75
		_box(Vector3(0.75, 1.15, 0.8), Vector3(cx, 0.65, cz), chest_m)
		for k in 5:
			_box(Vector3(0.02, 0.02, 0.6), Vector3(cx + 0.38, 0.3 + k * 0.2, cz), drawer)
		for wz in [-0.3, 0.3]:
			_cyl(0.05, 0.05, Vector3(cx + 0.2, 0.05, cz + wz), steel)
	# tyre rack
	var tire := TorusMesh.new()
	tire.inner_radius = 0.2
	tire.outer_radius = 0.34
	tire.rings = 24
	var tire_m := _std(Color(0.025, 0.025, 0.028), 0.85)
	_box(Vector3(0.6, 0.05, 3.0), Vector3(-HALL_X + 0.6, 1.6, 12.0), steel)
	for k in 7:
		for row in [0.0, 1.0]:
			var t := MeshInstance3D.new()
			t.mesh = tire
			t.material_override = tire_m
			t.position = Vector3(-HALL_X + 0.6, 0.36 + row * 1.6 * 0.95, 10.8 + k * 0.4)
			t.rotation.z = PI * 0.5
			t.scale = Vector3(1, 1.5, 1)
			add_child(t)
	# --- right side: vending machines ---
	for k in 2:
		var vz := 4.0 + k * 1.05
		var vx := HALL_X - 0.6
		_box(Vector3(0.8, 1.85, 1.0), Vector3(vx, 0.93, vz), _std(Color(0.85, 0.87, 0.9) if k == 0 else Color(0.1, 0.25, 0.6), 0.3, 0.3))
		var face_c := Color(0.75, 0.9, 1.0) if k == 0 else Color(1.0, 0.85, 0.6)
		_box(Vector3(0.02, 0.9, 0.86), Vector3(vx - 0.41, 1.25, vz), _emit(face_c, 2.2))
		for r in 3:
			for c in 5:
				_box(Vector3(0.03, 0.18, 0.08), Vector3(vx - 0.43, 0.95 + r * 0.28, vz - 0.32 + c * 0.16),
					_std(Color.from_hsv(rng.randf(), 0.7, 0.8), 0.3))
		_label("FREDDE" if k == 0 else "CALDE", LATIN, 36, (Color(0.3, 0.6, 1.0) if k == 0 else Color(1.0, 0.25, 0.2)) * 2.0,
			Vector3(vx - 0.43, 0.72, vz), Vector3(0, -PI * 0.5, 0), 0.004)
		_omni(face_c, 0.9, 3.0, Vector3(vx - 0.9, 1.3, vz))
	# oil drums
	var drum_cols := [Color(0.1, 0.25, 0.55), Color(0.6, 0.08, 0.06), Color(0.15, 0.4, 0.15)]
	for k in 5:
		var p := Vector3(HALL_X - 0.6 - (k % 2) * 0.62, 0.45, -10.5 + (k / 2) * 0.62)
		_cyl(0.29, 0.9, p, _std(drum_cols[k % 3], 0.4, 0.6))
		_cyl(0.3, 0.03, p + Vector3(0, 0.25, 0), steel)
		_cyl(0.3, 0.03, p + Vector3(0, -0.2, 0), steel)
	# compressor
	var cx2 := HALL_X - 0.8
	var tank := _cyl(0.32, 1.4, Vector3(cx2, 0.5, -1.5), _std(Color(0.7, 0.08, 0.06), 0.35, 0.5))
	tank.rotation.x = PI * 0.5
	_box(Vector3(0.4, 0.35, 0.5), Vector3(cx2, 1.0, -1.5), _std(Color(0.12, 0.12, 0.13), 0.5, 0.6))
	# lounge: sofa + low table under a neon sign
	var sz := 11.5
	var sofa := _std(Color(0.12, 0.05, 0.12), 0.9)
	_box(Vector3(0.9, 0.45, 2.6), Vector3(HALL_X - 0.75, 0.23, sz), sofa)
	_box(Vector3(0.25, 0.6, 2.6), Vector3(HALL_X - 0.3, 0.6, sz), sofa)
	_box(Vector3(0.8, 0.35, 0.25), Vector3(HALL_X - 0.75, 0.55, sz - 1.25), sofa)
	_box(Vector3(0.8, 0.35, 0.25), Vector3(HALL_X - 0.75, 0.55, sz + 1.25), sofa)
	_box(Vector3(0.7, 0.05, 1.2), Vector3(HALL_X - 1.9, 0.4, sz), _std(Color(0.05, 0.05, 0.06), 0.15, 0.3))
	_label("VU", LATIN, 160, Color("#ff2bb4") * 3.0, Vector3(HALL_X - 0.2, 2.2, sz), Vector3(0, -PI * 0.5, 0))
	_omni(Color("#ff2bb4"), 1.6, 4.5, Vector3(HALL_X - 0.9, 2.2, sz))
	# wall fans (left and right, high up)
	for p in [Vector3(-HALL_X + 0.2, 6.3, -12.0), Vector3(HALL_X - 0.2, 6.3, 0.0)]:
		var fan := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.4, 1.4)
		fan.mesh = q
		fan.material_override = _sh(FAN_SH, {"speed": 6.0})
		fan.position = p
		fan.rotation.y = PI * 0.5 if p.x < 0 else -PI * 0.5
		add_child(fan)
	# traffic cones by the door
	var cone_m := _std(Color(1.0, 0.35, 0.05), 0.5)
	for p in [Vector3(-3.0, 0, -15.6), Vector3(-2.3, 0, -15.2), Vector3(4.6, 0, -14.5)]:
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.03
		cm.bottom_radius = 0.17
		cm.height = 0.55
		cone.mesh = cm
		cone.material_override = cone_m
		cone.position = p + Vector3(0, 0.3, 0)
		add_child(cone)
		_box(Vector3(0.4, 0.03, 0.4), p + Vector3(0, 0.015, 0), _std(Color(0.05, 0.05, 0.05), 0.8))


## Dust motes drifting in the light.
func _build_dust() -> void:
	var p := GPUParticles3D.new()
	p.amount = 400
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.visibility_aabb = AABB(Vector3(-HALL_X, 0, -HALL_Z), Vector3(HALL_X * 2.0, HALL_H, HALL_Z * 2.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(HALL_X * 0.8, HALL_H * 0.4, HALL_Z * 0.8)
	pm.gravity = Vector3(0, -0.01, 0)
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.08
	pm.direction = Vector3(0.3, 0.2, 0.1)
	pm.spread = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.3
	pm.turbulence_noise_scale = 4.0
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.01, 0.01)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.95, 0.85, 0.35)
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 0.8
	m.distance_fade_max_distance = 2.5
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0, HALL_H * 0.45, 0)
	add_child(p)
