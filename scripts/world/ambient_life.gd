extends Node3D
## Animated ambient life around a built track (no people anywhere):
##  - trains running on the track's elevated rail lines (lit carriages, head/tail lights)
##  - a police-style helicopter (generic, unmarked) circling the city with a searchlight
##  - rooftop searchlight beams sweeping the clouds
##  - slow cargo ships crossing the bay with deck and mast lights
## Spawned by the track builder; reads track.rail_paths and track.landmarks.

const BEAM := preload("res://shaders/beam.gdshader")
const BLINK := preload("res://shaders/blink.gdshader")
const WINDOWS := preload("res://shaders/windows_strip.gdshader")
const MeshBag := preload("res://scripts/track/mesh_bag.gd")

const CAR_LEN := 19.5
const CAR_GAP := 1.0

var track: Node3D
var _trains: Array = []       ## {path, cum, cars: Array[Node3D], s, speed, wait, light}
var _heli: Node3D
var _heli_rotor: Node3D
var _heli_beam: Node3D
var _heli_t := 0.0
var _heli_c := Vector3.ZERO
var _lights: Array = []       ## [pivot, base_yaw, phase, speed, tilt]
var _ships: Array = []        ## [node, axis, from, to, speed]
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4242
	if track == null:
		return
	var k := 0
	for path in track.rail_paths:
		_add_train(path, 6 if k > 0 else 5, 22.0 + k * 3.0, k)
		k += 1
	var lm: Dictionary = track.landmarks
	if lm.has("heli_center"):
		_make_heli(lm["heli_center"])
	for key in lm:
		if str(key).begins_with("searchlight"):
			_make_searchlight(lm[key])
	if lm.has("ship_lane"):
		var c: Vector3 = lm["ship_lane"]
		if track.layout.has("water_z"):
			_make_ship(Vector3(-600, 0, c.z), Vector3(1700, 0, c.z), 5.0, 0.15)
			_make_ship(Vector3(1700, 0, c.z + 180.0), Vector3(-600, 0, c.z + 180.0), 3.5, 0.7)
		else:
			_make_ship(Vector3(c.x, 0, -900), Vector3(c.x, 0, 700), 4.0, 0.3)


func _process(delta: float) -> void:
	_t += delta
	for tr in _trains:
		_update_train(tr, delta)
	if _heli:
		_update_heli(delta)
	for l in _lights:
		var pivot: Node3D = l[0]
		var yaw: float = l[1] + sin(_t * l[3] + l[2]) * 0.9
		var tilt: float = l[4] + sin(_t * l[3] * 0.7 + l[2] * 2.0) * 0.12
		pivot.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt)
	for s in _ships:
		var n: Node3D = s[0]
		var from: Vector3 = s[2]
		var to: Vector3 = s[3]
		var L := from.distance_to(to)
		var f := fposmod(_t * float(s[4]) / L + float(s[1]), 1.0)
		n.position = from.lerp(to, f)


# --------------------------------------------------------------------------------------
# Trains
# --------------------------------------------------------------------------------------

func _add_train(path: PackedVector3Array, n_cars: int, speed: float, k: int) -> void:
	var cum := PackedFloat32Array()
	cum.resize(path.size())
	for i in range(1, path.size()):
		cum[i] = cum[i - 1] + path[i].distance_to(path[i - 1])
	var root := Node3D.new()
	root.name = "Train%d" % k
	add_child(root)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.62, 0.64, 0.68)
	body_mat.metallic = 0.7
	body_mat.roughness = 0.3
	var stripe := StandardMaterial3D.new()
	stripe.albedo_color = [Color(0.1, 0.6, 0.3), Color(0.9, 0.45, 0.05)][k % 2]
	stripe.emission_enabled = true
	stripe.emission = stripe.albedo_color
	stripe.emission_energy_multiplier = 0.4
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.05, 0.06)
	var head := StandardMaterial3D.new()
	head.albedo_color = Color(1, 1, 0.9)
	head.emission_enabled = true
	head.emission = Color(1, 0.97, 0.85)
	head.emission_energy_multiplier = 9.0
	var tail := StandardMaterial3D.new()
	tail.albedo_color = Color(0.4, 0.02, 0.02)
	tail.emission_enabled = true
	tail.emission = Color(1, 0.05, 0.03)
	tail.emission_energy_multiplier = 6.0
	var win_mat := ShaderMaterial.new()
	win_mat.shader = WINDOWS
	var cars: Array[Node3D] = []
	for c in n_cars:
		var car := Node3D.new()
		root.add_child(car)
		var bag := MeshBag.new()
		bag.box(body_mat, Transform3D(Basis(), Vector3(0, 1.85, 0)), Vector3(2.9, 3.0, CAR_LEN))
		bag.box(dark, Transform3D(Basis(), Vector3(0, 0.45, 0)), Vector3(2.4, 0.6, CAR_LEN - 2.0))
		for sx: float in [-1.0, 1.0]:
			bag.box(stripe, Transform3D(Basis(), Vector3(sx * 1.46, 1.0, 0)), Vector3(0.02, 0.22, CAR_LEN - 0.4))
		if c == 0:
			for sx: float in [-1.0, 1.0]:
				bag.box(head, Transform3D(Basis(), Vector3(sx * 0.9, 1.2, -CAR_LEN * 0.5 - 0.02)), Vector3(0.4, 0.2, 0.06))
		if c == n_cars - 1:
			for sx: float in [-1.0, 1.0]:
				bag.box(tail, Transform3D(Basis(), Vector3(sx * 0.9, 1.2, CAR_LEN * 0.5 + 0.02)), Vector3(0.3, 0.18, 0.06))
		bag.flush(car, "car", false, 1800.0)
		for sx: float in [-1.0, 1.0]:
			var q := QuadMesh.new()
			q.size = Vector2(CAR_LEN - 2.0, 1.1)
			var mi := MeshInstance3D.new()
			mi.mesh = q
			mi.material_override = win_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.transform = Transform3D(Basis(Vector3.UP, sx * PI * 0.5), Vector3(sx * 1.47, 2.2, 0))
			mi.set_instance_shader_parameter("n_win", 9.0)
			mi.set_instance_shader_parameter("seed", float(c * 2) + sx)
			mi.visibility_range_end = 1800.0
			car.add_child(mi)
		car.visible = false
		cars.append(car)
	var light := OmniLight3D.new()
	light.light_color = Color(0.8, 0.9, 1.0)
	light.light_energy = 2.0
	light.omni_range = 14.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 200.0
	light.distance_fade_length = 40.0
	root.add_child(light)
	_trains.append({"path": path, "cum": cum, "cars": cars, "s": _rng.randf_range(0.0, cum[-1]), "speed": speed,
		"wait": 0.0, "light": light, "len": cum[-1]})


func _sample_path(path: PackedVector3Array, cum: PackedFloat32Array, d: float) -> Transform3D:
	# binary search for the segment
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if cum[mid] < d:
			lo = mid
		else:
			hi = mid
	var seg := maxf(cum[hi] - cum[lo], 0.001)
	var f := clampf((d - cum[lo]) / seg, 0.0, 1.0)
	var p := path[lo].lerp(path[hi], f)
	var dir := path[hi] - path[lo]
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	return Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), p)


func _update_train(tr: Dictionary, delta: float) -> void:
	var cars: Array = tr["cars"]
	var L: float = tr["len"]
	if tr["wait"] > 0.0:
		tr["wait"] -= delta
		return
	tr["s"] += float(tr["speed"]) * delta
	var s: float = tr["s"]
	var total := cars.size() * (CAR_LEN + CAR_GAP)
	if s - total > L:
		tr["s"] = 0.0
		tr["wait"] = _rng.randf_range(6.0, 20.0)
		for c in cars:
			(c as Node3D).visible = false
		return
	var path: PackedVector3Array = tr["path"]
	var cum: PackedFloat32Array = tr["cum"]
	for k in cars.size():
		var car: Node3D = cars[k]
		var d := s - k * (CAR_LEN + CAR_GAP) - CAR_LEN * 0.5
		if d < CAR_LEN * 0.5 or d > L - CAR_LEN * 0.5:
			car.visible = false
			continue
		car.visible = true
		car.transform = _sample_path(path, cum, d)
	var mid := clampf(s - total * 0.5, 0.0, L)
	(tr["light"] as OmniLight3D).position = _sample_path(path, cum, mid).origin + Vector3.UP * 2.0


# --------------------------------------------------------------------------------------
# Helicopter
# --------------------------------------------------------------------------------------

func _blink(c: Color, rate: float, duty: float, dbl := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BLINK
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("rate", rate)
	m.set_shader_parameter("duty", duty)
	m.set_shader_parameter("energy", 14.0)
	m.set_shader_parameter("double_flash", dbl)
	return m


func _dot(parent: Node3D, mat: Material, p: Vector3, r: float) -> void:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 6
	sm.rings = 3
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = mat
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _make_heli(c: Vector3) -> void:
	_heli_c = c
	_heli = Node3D.new()
	_heli.name = "Helicopter"
	add_child(_heli)
	var body := StandardMaterial3D.new()
	body.albedo_color = Color(0.08, 0.08, 0.1)
	body.metallic = 0.5
	body.roughness = 0.4
	var bag := MeshBag.new()
	bag.box(body, Transform3D(Basis(), Vector3(0, 0, 0)), Vector3(2.2, 2.2, 5.0))
	bag.box(body, Transform3D(Basis(), Vector3(0, 0.3, 5.0)), Vector3(0.5, 0.5, 6.0))
	bag.box(body, Transform3D(Basis(), Vector3(0, 1.0, 7.8)), Vector3(0.15, 1.6, 0.9))
	bag.box(body, Transform3D(Basis(), Vector3(0, -1.4, 0)), Vector3(2.0, 0.12, 3.6))
	bag.flush(_heli, "heli", false, 3000.0)
	_heli_rotor = Node3D.new()
	_heli_rotor.position = Vector3(0, 1.35, 0)
	_heli.add_child(_heli_rotor)
	var rotor := StandardMaterial3D.new()
	rotor.albedo_color = Color(0.05, 0.05, 0.05, 0.35)
	rotor.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rotor.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rb := MeshBag.new()
	rb.box(rotor, Transform3D(Basis(), Vector3.ZERO), Vector3(11.0, 0.06, 0.4))
	rb.box(rotor, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO), Vector3(11.0, 0.06, 0.4))
	rb.flush(_heli_rotor, "rotor", false, 1500.0)
	_dot(_heli, _blink(Color(1, 0.05, 0.03), 1.0, 0.5), Vector3(-1.2, 0, 0), 0.15)
	_dot(_heli, _blink(Color(0.1, 1, 0.2), 1.0, 0.5), Vector3(1.2, 0, 0), 0.15)
	_dot(_heli, _blink(Color(1, 1, 1), 0.9, 0.12, true), Vector3(0, -1.2, 1.5), 0.18)
	_dot(_heli, _blink(Color(1, 0.08, 0.03), 0.6, 0.35), Vector3(0, 1.8, 0.5), 0.18)
	# searchlight cone + a real spot light sweeping the streets
	_heli_beam = Node3D.new()
	_heli_beam.position = Vector3(0, -1.3, -2.0)
	_heli.add_child(_heli_beam)
	var cone := _beam_mesh(160.0, 0.4, 14.0, Color(0.9, 0.95, 1.0), 0.12)
	_heli_beam.add_child(cone)
	var sl := SpotLight3D.new()
	sl.light_color = Color(0.9, 0.95, 1.0)
	sl.light_energy = 40.0
	sl.spot_range = 230.0
	sl.spot_angle = 5.5
	sl.spot_attenuation = 0.4
	sl.shadow_enabled = false
	# SpotLight shines along its -Z: point it down the beam (beam axis = pivot -Y)
	sl.basis = Basis(Vector3.RIGHT, -PI * 0.5)
	_heli_beam.add_child(sl)


func _update_heli(delta: float) -> void:
	_heli_t += delta
	var w := 0.045
	var a := _heli_t * w
	var p := _heli_c + Vector3(cos(a) * 460.0, sin(_heli_t * 0.3) * 6.0, sin(a) * 320.0)
	var vel := Vector3(-sin(a) * 460.0, 0, cos(a) * 320.0) * w
	_heli.position = p
	_heli.basis = Basis.looking_at(vel.normalized(), Vector3.UP) * Basis(Vector3.FORWARD, 0.12) * Basis(Vector3.RIGHT, -0.08)
	_heli_rotor.rotate_y(delta * 38.0)
	# beam aims at the ground, sweeping in a slow figure-eight
	var aim := Vector3(sin(_heli_t * 0.37) * 0.45, -1.0, cos(_heli_t * 0.23) * 0.35 - 0.2).normalized()
	var local := _heli.basis.inverse() * aim
	_heli_beam.basis = _down_to(local)


## Basis whose -Y axis points along dir.
func _down_to(dir: Vector3) -> Basis:
	var y := -dir.normalized()
	var x := y.cross(Vector3.FORWARD)
	if x.length_squared() < 0.001:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## Cone mesh for a light beam: the source sits at the parent's origin, the beam extends
## along the parent's -Y.
func _beam_mesh(length: float, r0: float, r1: float, col: Color, intensity: float) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r0
	cm.bottom_radius = r1
	cm.height = length
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	var mat := ShaderMaterial.new()
	mat.shader = BEAM
	mat.set_shader_parameter("color", col)
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("length_m", length)
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.position = Vector3(0, -length * 0.5, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = length
	return mi


# --------------------------------------------------------------------------------------
# Searchlights
# --------------------------------------------------------------------------------------

func _make_searchlight(p: Vector3) -> void:
	var base := Node3D.new()
	base.position = p
	add_child(base)
	var housing := MeshBag.new()
	housing.box(_dark_mat(), Transform3D(Basis(), Vector3(0, -0.6, 0)), Vector3(2.0, 1.2, 2.0))
	housing.flush(base, "searchlight", false, 3000.0)
	var pivot := Node3D.new()
	base.add_child(pivot)
	# beam points up: flip so the cone's -Y extends into the sky
	var holder := Node3D.new()
	holder.basis = Basis(Vector3.RIGHT, PI)
	pivot.add_child(holder)
	holder.add_child(_beam_mesh(700.0, 0.8, 26.0, Color(0.75, 0.82, 1.0), 0.09))
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(4, 4, 4.5)
	var sm := SphereMesh.new()
	sm.radius = 0.9
	sm.height = 1.8
	var gm := MeshInstance3D.new()
	gm.mesh = sm
	gm.material_override = glow
	pivot.add_child(gm)
	_lights.append([pivot, _rng.randf() * TAU, _rng.randf() * TAU, _rng.randf_range(0.18, 0.32), _rng.randf_range(0.35, 0.6)])


func _dark_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.06, 0.07)
	m.metallic = 0.6
	m.roughness = 0.4
	return m


# --------------------------------------------------------------------------------------
# Ships
# --------------------------------------------------------------------------------------

func _make_ship(from: Vector3, to: Vector3, speed: float, phase: float) -> void:
	var ship := Node3D.new()
	ship.name = "Ship"
	add_child(ship)
	var dir := (to - from).normalized()
	ship.basis = Basis.looking_at(dir, Vector3.UP)
	var hull := StandardMaterial3D.new()
	hull.albedo_color = [Color(0.35, 0.06, 0.05), Color(0.08, 0.12, 0.2)][int(phase * 10.0) % 2]
	hull.roughness = 0.6
	var deck := StandardMaterial3D.new()
	deck.albedo_color = Color(0.75, 0.75, 0.72)
	var bag := MeshBag.new()
	bag.box(hull, Transform3D(Basis(), Vector3(0, 2.0, 0)), Vector3(22.0, 8.0, 130.0))
	bag.box(deck, Transform3D(Basis(), Vector3(0, 9.5, 52.0)), Vector3(18.0, 7.0, 12.0))
	bag.box(deck, Transform3D(Basis(), Vector3(0, 14.0, 52.0)), Vector3(12.0, 2.0, 8.0))
	var cols := [Color(0.55, 0.12, 0.08), Color(0.08, 0.25, 0.45), Color(0.15, 0.4, 0.2), Color(0.6, 0.45, 0.1)]
	for row in 7:
		for lay in _rng.randi_range(1, 3):
			var cm := StandardMaterial3D.new()
			cm.albedo_color = cols[(row + lay) % cols.size()]
			bag.box(cm, Transform3D(Basis(), Vector3(0, 7.3 + lay * 2.6, -45.0 + row * 13.0)), Vector3(17.0, 2.5, 12.0))
	bag.flush(ship, "ship", false, 4000.0)
	var win := ShaderMaterial.new()
	win.shader = WINDOWS
	for sx: float in [-1.0, 1.0]:
		var q := QuadMesh.new()
		q.size = Vector2(11.0, 1.4)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = win
		mi.transform = Transform3D(Basis(Vector3.UP, sx * PI * 0.5), Vector3(sx * 9.02, 10.5, 52.0))
		mi.set_instance_shader_parameter("n_win", 6.0)
		ship.add_child(mi)
	var white := _blink(Color(1, 1, 0.9), 0.0, 1.0)
	_dot(ship, white, Vector3(0, 22.0, 52.0), 0.4)
	_dot(ship, white, Vector3(0, 16.0, -60.0), 0.4)
	_dot(ship, _blink(Color(1, 0.05, 0.03), 0.0, 1.0), Vector3(-9.0, 12.0, 46.0), 0.35)
	_dot(ship, _blink(Color(0.1, 1, 0.2), 0.0, 1.0), Vector3(9.0, 12.0, 46.0), 0.35)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.8, 0.55)
	l.light_energy = 3.0
	l.omni_range = 40.0
	l.position = Vector3(0, 16.0, 40.0)
	ship.add_child(l)
	_ships.append([ship, phase, from, to, speed])
