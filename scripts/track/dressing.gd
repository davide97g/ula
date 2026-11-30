extends RefCounted
## District dressing for a built track: gives every zone its own identity, landmarks and
## road character. prepare() runs before the city (reserves space: rail viaducts, water,
## landmark footprints); dress() runs after the racing line (needs corners).
##
##  street  : shopping-street gate arches, paper lantern strings across the road, tenant
##            sign stacks, arcade fronts and hall marquees with light chasers, steam vents
##  avenue  : rail viaduct with izakaya under the arches, giant LED screens, lane-closure
##            works zone (cones, arrow board, barricades, work light), start/finish gantry
##  highway : parallel rail viaduct (train), sound walls, direction gantries, LED boards
##  tunnel  : portals with name plates and lane signals, jet fans, emergency bays
##  harbor  : water, quay, container stacks, ship-to-shore cranes, Ferris wheel, lit
##            suspension bridge, sea fog
##  dock    : drift venue: floodlight masts, clipping-point boards, tyre walls, judge tower
##  global  : Shinkai Tower, distant skyline, chevron boards on hard corners, manholes,
##            painted road text
## Facing conventions: Label3D / QuadMesh fronts are local +Z.

const Tracks := preload("res://scripts/track/tracks.gd")
const Kit := preload("res://scripts/track/kit.gd")
const MeshBag := preload("res://scripts/track/mesh_bag.gd")
const LED := preload("res://shaders/led_billboard.gdshader")
const CHASER := preload("res://shaders/chaser.gdshader")
const STEAM := preload("res://shaders/steam.gdshader")
const WATER := preload("res://shaders/water.gdshader")
const LANTERN := preload("res://shaders/lantern.gdshader")
const DOTS := preload("res://shaders/light_dots.gdshader")
const CHEVRON := preload("res://shaders/chevron.gdshader")
const FAN := preload("res://shaders/fan.gdshader")
const MANHOLE := preload("res://shaders/manhole.gdshader")
const WINDOWS := preload("res://shaders/windows_strip.gdshader")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const STEP := 2.0

var b                         ## the track builder (untyped: dynamic calls into it)
var rng: RandomNumberGenerator
var root: Node3D
var labels: Node3D
var m := 0
var _water_rect := Rect2()
var _station_span: Array = []      ## [path index from, to] of the avenue rail line covered by the station


# ======================================================================================
# prepare: reserve space before the city is placed
# ======================================================================================

func prepare(builder: Node3D) -> void:
	b = builder
	m = b.pts.size()
	var lay: Dictionary = b.layout
	# Harbour water (Shinkai: south of water_z; Kaigan: east of water_x).
	if lay.has("water_z"):
		var wz: float = lay["water_z"]
		_water_rect = Rect2(-1500.0, wz, 4500.0, 2500.0)
	elif lay.has("water_x"):
		var wx: float = lay["water_x"]
		_water_rect = Rect2(wx, -2000.0, 2500.0, 4000.0)
	if _water_rect.size.x > 0.0:
		b.keepouts.append(_water_rect)
	# Rail viaducts: avenue (left side, behind the sidewalk) and the expressway (outside).
	# Avenue rail line on its viaduct (left), far enough out for the station stair to land
	# on the sidewalk; rails at 9.6 m to match the station deck.
	for run in _runs("avenue"):
		var path := _offset_path(run, -1.0, 13.5, 9.6, true, 300.0)
		if path.size() > 10:
			b.rail_paths.append(path)
			b.setbacks["avenue:-1"] = 18.7
			if b.track_id.begins_with("shinkai") and _station_span.is_empty():
				_plan_station(path)
	for run in _runs("highway"):
		var path := _offset_path(run, -1.0, 34.0, 13.0, false, 260.0)
		if path.size() > 10:
			b.rail_paths.append(path)
	for path in b.rail_paths:
		var pp: PackedVector3Array = path
		for k in range(0, pp.size(), 3):
			b.keepouts.append(Rect2(pp[k].x - 8.0, pp[k].z - 8.0, 16.0, 16.0))
	# Harbour quay band (containers + cranes go there, not warehouses).
	for run in _runs("harbor"):
		for j in range(0, run[1], 4):
			var i: int = (run[0] + j) % m
			var p: Vector3 = b.pts[i] - b.rights[i] * (b.half_w[i] + b.sidewalk(i) + 24.0)
			b.keepouts.append(Rect2(p.x - 20.0, p.z - 20.0, 40.0, 40.0))
	# Landmarks.
	var c := Vector3.ZERO
	for p in b.pts:
		c += p
	c /= float(m)
	c.y = 0.0
	if b.track_id == "shinkai":
		b.landmarks["tower"] = c
		b.landmarks["wheel"] = Vector3(55, 0, 740)
		b.landmarks["bridge_z"] = Vector3(0, 0, 1180)
		b.landmarks["heli_center"] = c + Vector3(0, 150, 0)
		b.landmarks["searchlight_a"] = Vector3(260, 60, -560)
		b.landmarks["searchlight_b"] = Vector3(-120, 80, 120)
		b.landmarks["searchlight_c"] = Vector3(980, 70, 260)
		b.landmarks["ship_lane"] = Vector3(0, 0, 900)
		_keep_circle(c, 30.0)
		_keep_circle(Vector3(55, 0, 740), 50.0)
	else:
		b.landmarks["heli_center"] = c + Vector3(-300, 140, 0)
		b.landmarks["searchlight_a"] = Vector3(-700, 90, -200)
		b.landmarks["searchlight_b"] = Vector3(-650, 70, 300)
		b.landmarks["ship_lane"] = Vector3(260, 0, 0)
		b.landmarks["bridge_x"] = Vector3(620, 0, 0)


## Elevated station on the straight part of the avenue rail line, about 180 m before the
## start line, facing the road; its stair lands on the avenue sidewalk.
func _plan_station(path: PackedVector3Array) -> void:
	var start_i := int(float(b.layout.get("start_offset", 40.0)) / STEP)
	var target: int = (start_i - 95 + m) % m
	var best := -1
	var bd := INF
	for k in range(100, path.size() - 100):
		var d: float = (path[k] - b.pts[target]).length_squared()
		if d < bd:
			bd = d
			best = k
	if best < 0:
		return
	var a := path[best - 22] - path[best]
	var c := path[best + 22] - path[best]
	a.y = 0.0
	c.y = 0.0
	if a.normalized().dot(-c.normalized()) < 0.995:
		return
	var x := (c - a).normalized()
	var z := x.cross(Vector3.UP)            # right of the rail direction = toward the race road
	b.station_xf = Transform3D(Basis(x, Vector3.UP, z), Vector3(path[best].x, 0.0, path[best].z))
	b.station_i = b.nearest_sample(path[best])
	_station_span = [best - 23, best + 23]
	# the stair housing reaches over the sidewalk: solid
	b.add_box_collider(Transform3D(b.station_xf.basis, b.station_xf * Vector3(8.75, 4.5, 12.0)), Vector3(5.2, 9.0, 9.0))


func _keep_circle(p: Vector3, r: float) -> void:
	b.keepouts.append(Rect2(p.x - r, p.z - r, r * 2.0, r * 2.0))


## Contiguous runs [start, count] of a zone (handles the wrap at index 0).
func _runs(zone: String) -> Array:
	var res := []
	var s0 := -1
	for k in m:
		if b.zones[k] != zone:
			s0 = k
			break
	if s0 < 0:
		return [[0, m]]
	var cur := -1
	var cnt := 0
	for k in m:
		var idx := (s0 + k) % m
		if b.zones[idx] == zone:
			if cur < 0:
				cur = idx
				cnt = 0
			cnt += 1
		elif cur >= 0:
			res.append([cur, cnt])
			cur = -1
	if cur >= 0:
		res.append([cur, cnt])
	return res


## Offset polyline beside a zone run at constant height; optionally trimmed to its straight
## middle; extended straight at both ends so trains appear/disappear far away.
func _offset_path(run: Array, side: float, extra: float, y: float, trim: bool, ext: float) -> PackedVector3Array:
	var s: int = run[0]
	var n: int = run[1]
	var idx: Array[int] = []
	for j in n:
		idx.append((s + j) % m)
	if trim and idx.size() > 20:
		var mid: Vector3 = b.tans[idx[idx.size() / 2]]
		while idx.size() > 10 and (b.tans[idx[0]] as Vector3).dot(mid) < 0.985:
			idx.pop_front()
		while idx.size() > 10 and (b.tans[idx[-1]] as Vector3).dot(mid) < 0.985:
			idx.pop_back()
	var out := PackedVector3Array()
	for i in idx:
		var p: Vector3 = b.pts[i] + b.rights[i] * side * (b.half_w[i] + b.sidewalk(i) + extra)
		p.y = y
		out.append(p)
	if out.size() < 4:
		return out
	# light smoothing of the offset curve
	for _it in 4:
		for k in range(1, out.size() - 1):
			out[k] = (out[k - 1] + out[k] * 2.0 + out[k + 1]) * 0.25
	var t0 := (out[0] - out[3]).normalized()
	var t1 := (out[-1] - out[-4]).normalized()
	var head := PackedVector3Array()
	var steps := int(ext / 4.0)
	for k in range(steps, 0, -1):
		head.append(out[0] + t0 * (k * 4.0))
	var res := head
	res.append_array(out)
	for k in range(1, steps + 1):
		res.append(out[-1] + t1 * (k * 4.0))
	return res


# ======================================================================================
# dress: everything visual after the city exists
# ======================================================================================

func dress(builder: Node3D) -> void:
	b = builder
	m = b.pts.size()
	rng = b.rng()
	root = Node3D.new()
	root.name = "Dressing"
	b.add_child(root)
	labels = Node3D.new()
	labels.name = "DressLabels"
	root.add_child(labels)
	_define_props()
	for path in b.rail_paths:
		_rail_viaduct(path, b.track_id == "shinkai" and path == b.rail_paths[0])
	if _water_rect.size.x > 0.0:
		_water()
	for run in _runs("street"):
		_street(run)
	for run in _runs("avenue"):
		_avenue(run)
	for run in _runs("highway"):
		_highway(run)
	for run in _runs("tunnel"):
		_tunnel(run)
	for run in _runs("harbor"):
		_harbor(run)
	for run in _runs("dock"):
		_dock(run)
	for c in b.closures:
		_works_zone(c)
	_start_gantry()
	_corners()
	_manholes()
	if b.track_id == "shinkai":
		_tower(b.landmarks["tower"])
		_ferris_wheel(b.landmarks["wheel"])
		_bridge_z(b.landmarks["bridge_z"].z, 150.0, 900.0)
		_distant_skyline(Vector3(1250, 0, -150), 600.0, 12)
		_distant_skyline(Vector3(350, 0, -1000), 500.0, 10)
	else:
		_bridge_x(b.landmarks["bridge_x"].x)
		_distant_skyline(Vector3(-900, 0, -100), 500.0, 16)
		_judge_tower()


# --------------------------------------------------------------------------------------
# shared props
# --------------------------------------------------------------------------------------

func _define_props() -> void:
	var lm := CylinderMesh.new()
	lm.top_radius = 0.26
	lm.bottom_radius = 0.26
	lm.height = 0.62
	lm.radial_segments = 10
	lm.rings = 2
	var lmat := ShaderMaterial.new()
	lmat.shader = LANTERN
	lmat.set_shader_parameter("energy", 3.2)
	b.props.define("lantern", lm, lmat, 320.0)
	var cm := BoxMesh.new()
	cm.size = Vector3(2.44, 2.6, 12.2)
	var cmat := StandardMaterial3D.new()
	cmat.vertex_color_use_as_albedo = true
	cmat.roughness = 0.55
	cmat.metallic = 0.4
	b.props.define("container", cm, cmat, 1200.0, true)
	var qm := QuadMesh.new()
	qm.size = Vector2(1.5, 1.0)
	var chm := ShaderMaterial.new()
	chm.shader = CHEVRON
	b.props.define("chevron", qm, chm, 300.0)
	var arrow := QuadMesh.new()
	arrow.size = Vector2(2.6, 1.5)
	b.props.define("arrowboard", arrow, chm, 400.0)
	var bar := QuadMesh.new()
	bar.size = Vector2(1.8, 1.0)
	b.props.define("barricade2", bar, chm, 260.0)
	var dm := SphereMesh.new()
	dm.radius = 0.22
	dm.height = 0.44
	dm.radial_segments = 6
	dm.rings = 3
	var dw := ShaderMaterial.new()
	dw.shader = DOTS
	dw.set_shader_parameter("mode", 2)
	dw.set_shader_parameter("energy", 5.0)
	dw.set_shader_parameter("speed", 0.08)
	b.props.define("dot_pulse", dm, dw, 4000.0)
	var dr := ShaderMaterial.new()
	dr.shader = DOTS
	dr.set_shader_parameter("mode", 0)
	dr.set_shader_parameter("energy", 4.0)
	b.props.define("dot_static", dm, dr, 2500.0)
	var tm := SphereMesh.new()
	tm.radius = 0.6
	tm.height = 1.2
	tm.radial_segments = 6
	tm.rings = 3
	var td := ShaderMaterial.new()
	td.shader = DOTS
	td.set_shader_parameter("mode", 1)
	td.set_shader_parameter("energy", 5.0)
	td.set_shader_parameter("speed", 0.05)
	b.props.define("tower_dot", tm, td, 9000.0)
	var mh: Mesh = Kit.prop_source("manhole")
	var mhm := ShaderMaterial.new()
	mhm.shader = MANHOLE
	b.props.define("manhole", mh, mhm, 140.0)
	var post := CylinderMesh.new()
	post.top_radius = 0.05
	post.bottom_radius = 0.05
	post.height = 1.6
	post.radial_segments = 6
	b.props.define("post", post, b.mat("dark_metal"), 250.0)
	var bol := CylinderMesh.new()
	bol.top_radius = 0.28
	bol.bottom_radius = 0.22
	bol.height = 0.7
	bol.radial_segments = 8
	b.props.define("bollard", bol, b.std(Color(0.55, 0.5, 0.1), 0.5, 0.3), 300.0)
	var tyre := CylinderMesh.new()
	tyre.top_radius = 0.34
	tyre.bottom_radius = 0.34
	tyre.height = 0.24
	tyre.radial_segments = 10
	b.props.define("tyre", tyre, b.std(Color(0.03, 0.03, 0.03), 0.8), 300.0)
	var fanbody := CylinderMesh.new()
	fanbody.top_radius = 0.62
	fanbody.bottom_radius = 0.62
	fanbody.height = 3.6
	fanbody.radial_segments = 12
	b.props.define("jetfan", fanbody, b.std(Color(0.5, 0.52, 0.55), 0.35, 0.8), 260.0)
	var fq := QuadMesh.new()
	fq.size = Vector2(1.2, 1.2)
	var fmat := ShaderMaterial.new()
	fmat.shader = FAN
	b.props.define("fanface", fq, fmat, 200.0)
	var mast := CylinderMesh.new()
	mast.top_radius = 0.16
	mast.bottom_radius = 0.28
	mast.height = 18.0
	mast.radial_segments = 8
	b.props.define("mast", mast, b.mat("metal"), 900.0)
	var flood := BoxMesh.new()
	flood.size = Vector3(0.9, 0.6, 0.25)
	b.props.define("flood", flood, b.emit(Color(1.0, 0.97, 0.9), 9.0), 1500.0)
	var amber := SphereMesh.new()
	amber.radius = 0.12
	amber.height = 0.24
	amber.radial_segments = 6
	amber.rings = 3
	b.props.define("amber_blink", amber, b.blink_mat(Color(1.0, 0.6, 0.05), 1.4, 0.5, 8.0), 320.0)


func _mi(mesh: Mesh, mat: Material, xf: Transform3D, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else root).add_child(mi)
	return mi


func _label(text: String, size: int, col: Color, jp: bool, xf: Transform3D, vis := 300.0) -> Label3D:
	var l: Label3D = b.neon_label(text, size, col, jp)
	l.transform = xf
	l.visibility_range_end = vis
	labels.add_child(l)
	return l


## Transform whose +Z (front of quads/labels) faces `normal`.
func _facing(pos: Vector3, normal: Vector3) -> Transform3D:
	var n := Vector3(normal.x, 0, normal.z).normalized()
	return Transform3D(Basis.looking_at(-n, Vector3.UP), pos)


func _omni(pos: Vector3, col: Color, energy: float, rng_m: float, fade: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.position = pos
	b.fade(l, fade)
	root.add_child(l)
	return l


func _ground(i: int) -> Vector3:
	var p: Vector3 = b.pts[i]
	return p


## Point at lateral offset from the centre line (side +1 right / -1 left).
func _lat(i: int, side: float, off: float) -> Vector3:
	return b.pts[i] + b.rights[i] * side * off


func _wall_off(i: int) -> float:
	return b.half_w[i] + b.sidewalk(i)


## Giant LED screen with an original word overlay; `normal` = viewing side.
func _screen(pos: Vector3, normal: Vector3, w: float, h: float, word: String, seed: float) -> void:
	var xf := _facing(pos, normal)
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	var mat := ShaderMaterial.new()
	mat.shader = LED
	var pal := [[Color(1.0, 0.15, 0.6), Color(0.1, 0.8, 1.0), Color(1.0, 0.85, 0.1)],
		[Color(0.3, 0.2, 1.0), Color(0.1, 1.0, 0.6), Color(1.0, 0.4, 0.1)],
		[Color(1.0, 0.3, 0.1), Color(1.0, 0.1, 0.5), Color(0.2, 0.9, 1.0)],
		[Color(0.1, 1.0, 0.8), Color(0.6, 0.2, 1.0), Color(1.0, 1.0, 1.0)]]
	var p: Array = pal[int(seed * 7.0) % pal.size()]
	mat.set_shader_parameter("col_a", p[0])
	mat.set_shader_parameter("col_b", p[1])
	mat.set_shader_parameter("col_c", p[2])
	mat.set_shader_parameter("size", Vector2(w, h))
	mat.set_shader_parameter("seed", seed)
	var mi := _mi(q, mat, xf)
	mi.visibility_range_end = 1400.0
	# frame + back
	var bag := MeshBag.new()
	bag.box(b.mat("dark_metal"), xf * Transform3D(Basis(), Vector3(0, 0, -0.35)), Vector3(w + 0.8, h + 0.8, 0.6))
	bag.flush(root, "screen_frame", false, 1400.0)
	var jp := word.unicode_at(0) > 255
	var l := _label(word, 200, Color(1, 1, 1), jp, xf * Transform3D(Basis(), Vector3(0, -h * 0.18, 0.08)), 1400.0)
	l.pixel_size = w / 2600.0 if jp else w / 3200.0
	l.modulate = Color(2.2, 2.2, 2.2)


# --------------------------------------------------------------------------------------
# Rail viaducts (train paths)
# --------------------------------------------------------------------------------------

func _rail_viaduct(path: PackedVector3Array, shops: bool) -> void:
	var bag := MeshBag.new()
	var node := Node3D.new()
	node.name = "RailViaduct"
	root.add_child(node)
	var n := path.size()
	var conc: Material = b.mat("concrete_dark")
	var rail: Material = b.mat("metal")
	var shop_mat : StandardMaterial3D = b.lit_panel(Color(1.0, 0.75, 0.45))
	var span: Array = _station_span if path == b.rail_paths[0] else []
	for k in range(0, n - 2, 2):
		var a: Vector3 = path[k]
		var c: Vector3 = path[k + 2]
		var d := c - a
		d.y = 0.0
		if d.length() < 0.1:
			continue
		if not span.is_empty() and k + 2 > int(span[0]) and k < int(span[1]):
			continue
		var basis := Basis.looking_at(d.normalized(), Vector3.UP)
		var mid := (a + c) * 0.5
		var seg := d.length() + 0.05
		bag.box(conc, Transform3D(basis, mid + Vector3.UP * -0.6), Vector3(8.4, 1.2, seg))
		for s: float in [-1.0, 1.0]:
			bag.box(b.mat("concrete"), Transform3D(basis, mid + basis.x * s * 4.0 + Vector3.UP * 0.35), Vector3(0.3, 0.7, seg))
			bag.box(rail, Transform3D(basis, mid + basis.x * s * 1.6 + Vector3.UP * 0.08), Vector3(0.12, 0.12, seg))
		if k % 14 == 0 and not _in_side_road(a):
			# pier: two columns + cross head
			for s: float in [-1.0, 1.0]:
				var col_h: float = a.y - 1.2
				bag.box(b.mat("concrete"), Transform3D(basis, Vector3(a.x, col_h * 0.5, a.z) + basis.x * s * 2.8), Vector3(1.1, col_h, 1.1))
			bag.box(b.mat("concrete"), Transform3D(basis, a + Vector3.UP * -1.6), Vector3(7.4, 1.0, 1.4))
			if shops and k % 28 == 0 and k > 80 and k < n - 80:
				_under_arch_shop(bag, node, a, basis, shop_mat)
		if k % 24 == 0:
			# catenary mast + cross arm
			for s: float in [-1.0, 1.0]:
				bag.box(rail, Transform3D(basis, a + basis.x * s * 3.6 + Vector3.UP * 3.0), Vector3(0.18, 6.0, 0.18))
			bag.box(rail, Transform3D(basis, a + Vector3.UP * 5.8), Vector3(7.4, 0.16, 0.16))
			b.props.add("dot_static", Transform3D(Basis(), a + basis.x * 4.15 + Vector3.UP * 0.75), Color(0.5, 0.8, 1.0))
		if k % 160 == 0:
			bag.flush(node, "rail", true, 1600.0)
	bag.flush(node, "rail", true, 1600.0)


func _in_side_road(p: Vector3) -> bool:
	for jn in b.junctions:
		for sd in jn["sides"]:
			var i: int = jn["i"]
			var r: Vector3 = b.rights[i] * float(sd)
			var o: Vector3 = b.pts[i] + r * b.half_w[i]
			var q := Vector3(p.x, o.y, p.z) - o
			var along := q.dot(r)
			var lat: float = absf(q.dot(b.tans[i]))
			if along > -2.0 and along < 100.0 and lat < float(jn["width"]) * 0.5 + 4.5:
				return true
	return false


## Izakaya / yakitori stall under a viaduct arch: lit front, red lanterns, noren colours.
func _under_arch_shop(bag: MeshBag, node: Node3D, a: Vector3, basis: Basis, mat: Material) -> void:
	var g := Vector3(a.x, 0.0, a.z)
	# The road is on the viaduct's right (+basis.x) for the avenue line.
	var toward: Vector3 = basis.x
	var front := g + toward * 3.6 + basis.z * -6.0
	var xf := _facing(front + Vector3.UP * 1.6, toward)
	bag.box(mat, xf, Vector3(7.0, 3.2, 0.1))
	bag.box(b.mat("sign_back"), xf * Transform3D(Basis(), Vector3(0, 1.9, 0.1)), Vector3(7.2, 0.7, 0.2))
	var words := ["焼鳥", "居酒屋", "おでん", "ラーメン", "立ち飲み", "餃子"]
	var w: String = words[rng.randi() % words.size()]
	var l := _label(w, 90, Color(1.0, 0.85, 0.6), true, xf * Transform3D(Basis(), Vector3(0, 1.9, 0.22)), 220.0)
	l.modulate = Color(2.4, 2.0, 1.5)
	for k in 4:
		var lp: Vector3 = (xf * Transform3D(Basis(), Vector3(-2.7 + k * 1.8, 1.2, 0.5))).origin
		b.props.add("lantern", Transform3D(Basis(), lp + Vector3.UP * 1.2), Color(1.0, 0.12, 0.05), Color(rng.randf(), 0, 0, 0))
	_omni(front + toward * 1.5 + Vector3.UP * 2.0, Color(1.0, 0.6, 0.3), 1.8, 8.0, 140.0)


# --------------------------------------------------------------------------------------
# Water
# --------------------------------------------------------------------------------------

func _water() -> void:
	var r := _water_rect
	var pm := PlaneMesh.new()
	pm.size = Vector2(r.size.x, r.size.y)
	var mat := ShaderMaterial.new()
	mat.shader = WATER
	var mi := _mi(pm, mat, Transform3D(Basis(), Vector3(r.position.x + r.size.x * 0.5, 0.0, r.position.y + r.size.y * 0.5)))
	mi.name = "Water"
	# quay edge: low concrete kerb with a yellow line + bollards along the waterline
	var bag := MeshBag.new()
	var along_x: bool = b.layout.has("water_z")
	var x0 := -300.0
	var x1 := 1300.0
	if along_x:
		var z := r.position.y
		bag.box(b.mat("concrete"), Transform3D(Basis(), Vector3((x0 + x1) * 0.5, 0.15, z - 0.6)), Vector3(x1 - x0, 0.3, 1.2))
		bag.box(b.mat("wall_paint"), Transform3D(Basis(), Vector3((x0 + x1) * 0.5, 0.31, z - 0.6)), Vector3(x1 - x0, 0.02, 0.2))
		var x := x0
		while x < x1:
			b.props.add("bollard", Transform3D(Basis(), Vector3(x, 0.35, z - 1.6)))
			x += 12.0
	else:
		var x := r.position.x
		var z0 := -600.0
		var z1 := 400.0
		bag.box(b.mat("concrete"), Transform3D(Basis(), Vector3(x - 0.6, 0.15, (z0 + z1) * 0.5)), Vector3(1.2, 0.3, z1 - z0))
		bag.box(b.mat("wall_paint"), Transform3D(Basis(), Vector3(x - 0.6, 0.31, (z0 + z1) * 0.5)), Vector3(0.2, 0.02, z1 - z0))
		var z := z0
		while z < z1:
			b.props.add("bollard", Transform3D(Basis(), Vector3(x - 1.6, 0.35, z)))
			z += 12.0
	bag.flush(root, "quay", false, 1500.0)
	# low sea fog banks (show with volumetric fog on)
	for k in 3:
		var fv := FogVolume.new()
		fv.size = Vector3(500, 14, 160) if along_x else Vector3(160, 14, 500)
		var fm := FogMaterial.new()
		fm.density = 0.035
		fm.albedo = Color(0.7, 0.75, 0.85)
		fm.height_falloff = 0.25
		fm.edge_fade = 0.4
		fv.material = fm
		if along_x:
			fv.position = Vector3(100 + k * 450, 3.0, r.position.y + 90.0)
		else:
			fv.position = Vector3(r.position.x + 90.0, 3.0, -400 + k * 450)
		root.add_child(fv)


# --------------------------------------------------------------------------------------
# Street: Yako-dori shopping street
# --------------------------------------------------------------------------------------

func _street(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	if n < 20:
		return
	var bag := MeshBag.new()
	_gate((s + 6) % m, bag)
	_gate((s + n - 6) % m, bag)
	var wire: Material = b.mat("dark_metal")
	var lan_cols := [Color(1.0, 0.12, 0.05), Color(1.0, 0.92, 0.8), Color(1.0, 0.55, 0.12), Color(1.0, 0.25, 0.5)]
	var j := 14
	var stack_side := 1.0
	var arcade_n := 0
	var marquee_n := 0
	while j < n - 14:
		var i: int = (s + j) % m
		var w: float = _wall_off(i) + 0.2
		# lantern string across the road with a gentle sag
		if j % 8 == 0 and not b.edge_open(i, 1.0) and not b.edge_open(i, -1.0) and not _near_bridge(i):
			var a := _lat(i, -1.0, w) + Vector3.UP * 7.4
			var c := _lat(i, 1.0, w) + Vector3.UP * 7.4
			var segs := 10
			var prev := a
			var col: Color = lan_cols[(j / 8) % lan_cols.size()]
			for k in range(1, segs + 1):
				var t := float(k) / segs
				var p := a.lerp(c, t) + Vector3.DOWN * sin(t * PI) * 1.1
				bag.beam(wire, prev, p, 0.03)
				prev = p
				if k < segs:
					var lc: Color = col if k % 2 == 0 else lan_cols[(j / 8 + 1) % lan_cols.size()]
					b.props.add("lantern", Transform3D(Basis(), p + Vector3.DOWN * 0.45), lc, Color(rng.randf(), 0, 0, 0))
		# steam from sidewalk vents
		if j % 23 == 5:
			var sd := 1.0 if (j / 23) % 2 == 0 else -1.0
			if not b.edge_open(i, sd):
				_steam(_lat(i, sd, b.half_w[i] + 0.9) + Vector3.UP * 0.16, rng.randf())
		j += 1
	bag.flush(root, "street_dress", false, 600.0)


func _near_bridge(i: int) -> bool:
	for pb in b.ped_bridges:
		if absi(posmod(int(pb) - i + m / 2, m) - m / 2) < 6:
			return true
	return false


func _facade_free(i: int, side: float) -> bool:
	if b.edge_open(i, side):
		return false
	for ss in b.side_streets:
		if absi(int(ss[0]) - i) < 12 and float(ss[1]) == side:
			return false
	return true


## Shopping-street gate: two lit pillars and a crossbeam sign spanning the road.
func _gate(i: int, bag: MeshBag) -> void:
	var w: float = _wall_off(i) + 0.4
	var t: Vector3 = b.tans[i]
	var basis := Basis.looking_at(t, Vector3.UP)
	var red : StandardMaterial3D = b.std(Color(0.55, 0.05, 0.04), 0.4, 0.2)
	for s: float in [-1.0, 1.0]:
		var p := _lat(i, s, w)
		bag.box(red, Transform3D(basis, p + Vector3.UP * 4.6), Vector3(0.7, 9.2, 0.7))
		b.add_box_collider(Transform3D(basis, p + Vector3.UP * 4.6), Vector3(0.7, 9.2, 0.7))
		bag.box(b.emit(Color(1.0, 0.5, 0.15), 3.0), Transform3D(basis, p + Vector3.UP * 4.6 - b.rights[i] * s * 0.36), Vector3(0.05, 7.0, 0.3))
	var top: Vector3 = b.pts[i] + Vector3.UP * 9.6
	bag.box(red, Transform3D(basis, top), Vector3(w * 2.0 + 1.6, 0.5, 0.9))
	bag.box(b.mat("sign_back"), Transform3D(basis, top + Vector3.UP * 1.25), Vector3(w * 1.5, 2.0, 0.5))
	# curved roof cap
	bag.box(red, Transform3D(basis, top + Vector3.UP * 2.45), Vector3(w * 2.0 + 2.4, 0.3, 1.6))
	for face: float in [-1.0, 1.0]:
		var n: Vector3 = -t * face
		var xf := _facing(top + Vector3.UP * 1.3 + n * 0.27, n)
		var l := _label(Tracks.STREET_GATE[0], 150, Color(1.0, 0.85, 0.3), true, xf, 700.0)
		l.pixel_size = 0.011
		var l2 := _label(Tracks.STREET_GATE[1], 70, Color(0.3, 0.9, 1.0), false, xf * Transform3D(Basis(), Vector3(0, -0.85, 0.01)), 500.0)
		l2.pixel_size = 0.01
	# lantern row under the beam
	for k in range(-int(w), int(w) + 1, 2):
		b.props.add("lantern", Transform3D(Basis(), top + b.rights[i] * float(k) + Vector3.DOWN * 0.8), Color(1.0, 0.15, 0.05), Color(rng.randf(), 0, 0, 0))
	_omni(top + Vector3.DOWN * 2.0, Color(1.0, 0.6, 0.3), 2.5, 14.0, 220.0)


## Vertical stack of lit tenant signs on a building corner (bars, karaoke, clinics...).
func _sign_stack(i: int, side: float, bag: MeshBag) -> void:
	if not _facade_free(i, side):
		return
	var r: Vector3 = b.rights[i] * side
	var base := _lat(i, side, _wall_off(i) + 0.15)
	base.y = 0.0
	var n := rng.randi_range(4, 7)
	var y := 4.2
	for k in n:
		var col: Color = b.zone_color("street")
		var h := rng.randf_range(0.8, 1.2)
		var pc := base + Vector3.UP * (y + h * 0.5)
		var xf := _facing(pc - r * 0.9, -b.tans[i])
		bag.box(b.lit_panel(col), xf, Vector3(1.8, h, 0.25))
		bag.box(b.emit(col, 3.0), xf * Transform3D(Basis(), Vector3(0, -h * 0.5 + 0.03, 0)), Vector3(1.85, 0.06, 0.3))
		var words: Array = Tracks.SIGN_WORDS
		var l := Label3D.new()
		l.text = words[rng.randi() % words.size()]
		l.font = JP_FONT
		l.font_size = 64
		l.pixel_size = 0.0095
		l.modulate = Color(0.04, 0.04, 0.07)
		l.shaded = false
		l.double_sided = false
		l.visibility_range_end = 170.0
		l.transform = xf * Transform3D(Basis(), Vector3(0, 0, 0.14))
		labels.add_child(l)
		y += h + 0.12
	# the pole the stack hangs from
	bag.box(b.mat("dark_metal"), Transform3D(Basis(), base - r * 0.1 + Vector3.UP * (y * 0.5 + 1.0)), Vector3(0.12, y + 2.0, 0.12))


## Arcade front: chaser-lit glass shopfront with glowing cabinets inside and a big sign.
func _arcade(i: int, side: float, idx: int) -> void:
	var r: Vector3 = b.rights[i] * side
	var p := _lat(i, side, _wall_off(i) + 0.26)    # just in front of the facade (wall + 0.3)
	p.y = 0.0
	var q := QuadMesh.new()
	q.size = Vector2(8.0, 3.4)
	var mat := ShaderMaterial.new()
	mat.shader = CHASER
	var mi := _mi(q, mat, _facing(p + Vector3.UP * 1.9, -r))
	mi.set_instance_shader_parameter("size", Vector2(8.0, 3.4))
	mi.set_instance_shader_parameter("tint", [Color(1.0, 0.2, 0.7), Color(0.1, 0.9, 1.0), Color(1.0, 0.85, 0.2)][idx % 3])
	mi.set_instance_shader_parameter("seed", float(idx) * 1.7)
	mi.set_instance_shader_parameter("style", 0.0)
	mi.visibility_range_end = 350.0
	var word: String = ["ゲーム", "ARCADE", "ゲーム天国", "電光館"][idx % 4]
	var col: Color = [Color(1.0, 0.2, 0.7), Color(0.1, 0.9, 1.0), Color(1.0, 0.85, 0.2), Color(0.3, 1.0, 0.4)][idx % 4]
	_label(word, 150, col, word.unicode_at(0) > 255, _facing(p + Vector3.UP * 4.6 - r * 0.05, -r), 400.0)
	_omni(p - r * 2.0 + Vector3.UP * 2.0, col, 2.6, 10.0, 160.0)


## Hall marquee (pachinko-style generic): gold panel, running bulbs, invented hall name.
func _marquee(i: int, side: float, idx: int) -> void:
	var r: Vector3 = b.rights[i] * side
	var p := _lat(i, side, _wall_off(i) + 0.25)
	p.y = 0.0
	var q := QuadMesh.new()
	q.size = Vector2(11.0, 2.6)
	var mat := ShaderMaterial.new()
	mat.shader = CHASER
	var mi := _mi(q, mat, _facing(p + Vector3.UP * 5.8, -r))
	mi.set_instance_shader_parameter("size", Vector2(11.0, 2.6))
	mi.set_instance_shader_parameter("tint", Color(1.0, 0.9, 0.5))
	mi.set_instance_shader_parameter("seed", float(idx) * 3.1)
	mi.set_instance_shader_parameter("style", 1.0)
	mi.visibility_range_end = 450.0
	var word: String = Tracks.MARQUEE_WORDS[(idx * 3 + 1) % Tracks.MARQUEE_WORDS.size()]
	var l := _label(word, 160, Color(1.0, 0.95, 0.9), word.unicode_at(0) > 255, _facing(p + Vector3.UP * 5.8 - r * 0.06, -r), 450.0)
	l.modulate = Color(3.0, 0.4, 0.3)
	_omni(p - r * 3.0 + Vector3.UP * 4.0, Color(1.0, 0.7, 0.3), 2.0, 12.0, 160.0)


func _steam(p: Vector3, seed: float) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 4.5)
	var mat := ShaderMaterial.new()
	mat.shader = STEAM
	mat.set_shader_parameter("seed", seed * 10.0)
	var mi := _mi(q, mat, Transform3D(Basis(), p + Vector3.UP * 2.2))
	mi.visibility_range_end = 140.0
	b.props.add("manhole", Transform3D(Basis(), p + Vector3.UP * 0.005), Color.WHITE)


# --------------------------------------------------------------------------------------
# Avenue
# --------------------------------------------------------------------------------------

func _avenue(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	var words: Array = Tracks.SCREEN_WORDS
	var k := 0
	for j in range(40, n - 40, 110):
		var i: int = (s + j) % m
		# big screens on brackets off the right-hand towers, angled toward the oncoming cars
		# right-hand facades sit beyond the oncoming carriageway where the boulevard is divided
		var face: float = _wall_off(i) + 1.0 + (b.streets.OPP_AVE_W + b.streets.OPP_AVE_WALK if float(b.opp_r[i]) > 0.0 else 0.0)
		var p := _lat(i, 1.0, face - 1.6)
		p.y = rng.randf_range(16.0, 24.0)
		var nrm: Vector3 = (-b.rights[i] - b.tans[i] * 0.6).normalized()
		if not b.edge_open(i, 1.0):
			_screen(p, nrm, 18.0, 10.0, words[(k * 5 + 2) % words.size()], 0.13 + k * 0.29)
			var br := MeshBag.new()
			var wall_pt := _lat(i, 1.0, face + 1.5)
			for dy: float in [-3.5, 3.5]:
				br.beam(b.mat("dark_metal"), Vector3(wall_pt.x, p.y + dy, wall_pt.z), p + Vector3.UP * dy - nrm * 0.6, 0.5)
			br.flush(root, "screen_bracket", false, 1200.0)
			k += 1
	# lane arrows after the start and before the end of the avenue
	for j: int in [20, n - 30]:
		var i: int = (s + j) % m
		if b.zones[i] != "avenue":
			continue
		var lanes := 3
		var lw: float = (b.half_w[i] - 0.6) / lanes
		for side: float in [-1.0, 1.0]:
			for L in lanes:
				var p := _lat(i, side, (L + 0.5) * lw)
				b.road_text(labels, "↑", p, b.tans[i], 1.3)


# --------------------------------------------------------------------------------------
# Works zone (lane closure)
# --------------------------------------------------------------------------------------

func _works_zone(c: Dictionary) -> void:
	var i0: int = c["i0"]
	var i1: int = c["i1"]
	var side: float = c["side"]
	var cone_mesh: Mesh = Kit.prop("cone")["mesh"]
	var shape := CylinderShape3D.new()
	shape.radius = 0.2
	shape.height = 0.72
	# taper + line of cones along the closed lane's inner edge
	for k in range(i0 - 15, i1 + 1, 3):
		var i := (k + m) % m
		var taper := clampf(float(k - (i0 - 15)) / 15.0, 0.0, 1.0)
		var lat: float = b.half_w[i] - 3.8 * taper + 0.25
		var p := _lat(i, side, lat)
		var body := RigidBody3D.new()
		body.mass = 4.0
		body.can_sleep = true
		body.sleeping = true
		body.position = p + Vector3.UP * 0.37
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.mesh = cone_mesh
		mi.position.y = -0.36
		mi.visibility_range_end = 250.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		root.add_child(body)
		if k % 6 == 0:
			b.props.add("amber_blink", Transform3D(Basis(), p + Vector3.UP * 0.8), Color.WHITE, Color(float(k) * 0.07, 0, 0, 0))
	# arrow-board trailer at the head of the closure (collides)
	var ia := (i0 - 2 + m) % m
	var pa := _lat(ia, side, b.half_w[ia] - 1.9)
	var basis := Basis.looking_at(b.tans[ia], Vector3.UP)
	var bag := MeshBag.new()
	bag.box(b.std(Color(0.9, 0.9, 0.88), 0.5), Transform3D(basis, pa + Vector3.UP * 0.6), Vector3(2.0, 0.9, 3.0))
	bag.box(b.mat("dark_metal"), Transform3D(basis, pa + Vector3.UP * 2.0 + basis.z * 1.2), Vector3(0.15, 2.4, 0.15))
	b.add_box_collider(Transform3D(basis, pa + Vector3.UP * 0.6), Vector3(2.0, 1.2, 3.0))
	var dir := -side     # arrow points away from the closed side
	b.props.add("arrowboard", _facing(pa + Vector3.UP * 3.0 + basis.z * 1.3, -b.tans[ia]), Color.WHITE, Color(dir, 0.3, 1.0, 0))
	# barricades along the closed strip, near the kerb
	var cb: Dictionary = Kit.prop("construction_barrier", "blink")
	for k in range(i0, i1, 4):
		var i := k % m
		var p := _lat(i, side, b.half_w[i] - 0.9)
		b.kit_bat.add("construction_barrier", cb["mesh"], _facing(p, -b.tans[i]), Color.WHITE, Color(0, 0, 0, 0), 200.0, 0, 0.0, 300.0, true)
	# work light tower in the middle of the zone
	var im := ((i0 + i1) / 2) % m
	var pl := _lat(im, side, b.half_w[im] - 1.6)
	bag.box(b.mat("metal"), Transform3D(Basis(), pl + Vector3.UP * 3.5), Vector3(0.2, 7.0, 0.2))
	bag.box(b.std(Color(0.9, 0.75, 0.1), 0.5), Transform3D(basis, pl + Vector3.UP * 0.5), Vector3(1.4, 1.0, 2.2))
	b.add_box_collider(Transform3D(basis, pl + Vector3.UP * 0.5), Vector3(1.4, 1.0, 2.2))
	for k in 4:
		b.props.add("flood", Transform3D(Basis.looking_at(-b.rights[im] * side + Vector3.DOWN, Vector3.UP), pl + Vector3.UP * 7.0 + basis.x * (k - 1.5) * 0.5))
	var sl := SpotLight3D.new()
	sl.light_color = Color(1.0, 0.95, 0.85)
	sl.light_energy = 10.0
	sl.spot_range = 30.0
	sl.spot_angle = 55.0
	sl.transform = Transform3D(Basis.looking_at(Vector3.DOWN - b.rights[im] * side * 0.6, Vector3.UP), pl + Vector3.UP * 7.0)
	b.fade(sl, 220.0)
	root.add_child(sl)
	bag.flush(root, "works", true, 600.0)
	# road text before the zone
	var it := (i0 - 30 + m) % m
	b.road_text(labels, "工事中", _lat(it, side, b.half_w[it] - 2.0), b.tans[it], 1.0)


# --------------------------------------------------------------------------------------
# Highway
# --------------------------------------------------------------------------------------

func _highway(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	# (sound walls on the outer edge and the parallel deck are built by streets.gd)
	# direction gantries (invented destinations)
	var g := 0
	for j in range(24, n - 10, 130):
		var i: int = (s + j) % m
		_gantry(i, g)
		g += 1
	# roadside LED boards on tall poles outside the curve (left), facing oncoming traffic
	var words: Array = Tracks.SCREEN_WORDS
	for j: int in [int(n * 0.3), int(n * 0.72)]:
		var i: int = (s + j) % m
		var p := _lat(i, -1.0, _wall_off(i) + 11.0)
		p.y = b.pts[i].y + 11.0
		var nrm: Vector3 = (-b.tans[i] + b.rights[i] * 0.4).normalized()
		var pole_bag := MeshBag.new()
		pole_bag.box(b.mat("metal"), Transform3D(Basis(), Vector3(p.x, p.y * 0.5 - 2.0, p.z)), Vector3(1.2, p.y - 4.0, 1.2))
		pole_bag.flush(root, "board_pole", true, 1400.0)
		_screen(p, nrm, 16.0, 9.0, words[(j / 7) % words.size()], 0.61 + float(j % 5) * 0.11)


## Expressway direction gantry (GLB): green boards with invented destinations, facing the
## approaching cars.
func _gantry(i: int, g: int) -> void:
	var t: Vector3 = b.tans[i]
	t.y = 0.0
	t = t.normalized()
	var r: Vector3 = b.rights[i]
	var xf := Transform3D(Basis(r, Vector3.UP, -t), b.pts[i])      # +Z (sign faces) toward the cars
	var d: Dictionary = Kit.prop("gantry", "", Color(0.55, 0.58, 0.6))
	b.kit_bat.add("gantry", d["mesh"], xf, Color.WHITE, Color(rng.randf(), Kit.SIGN_GREEN, 0, 0), 300.0, 0, 0.0, 1000.0, true)
	var places: Array = Tracks.GANTRY_PLACES
	var arrows := ["↖", "↑", "↗"]
	var k := 0
	for a in d["anchors"]:
		var nm := str(a[0])
		if not nm.begins_with("sign_"):
			continue
		var ax: Transform3D = xf * (a[1] as Transform3D)
		var ex: Dictionary = a[2]
		var w: float = float(ex.get("w", 4.0))
		var pl: Array = places[(g * 3 + k) % places.size()]
		if g == 0 and k == 1:
			pl = ["湾岸高架", "BAYSHORE ELEV.", ""]
		var l := _label("%s %s" % [pl[0], arrows[k % 3]], 96, Color(1, 1, 1), true, Transform3D(ax.basis, ax.origin + ax.basis.z * 0.03 + Vector3.UP * 0.4), 600.0)
		l.modulate = Color(1.6, 1.6, 1.6)
		l.pixel_size = minf(0.011, w * 0.8 / (96.0 * (str(pl[0]).length() + 1.5)))
		var sub := ("%s  %s km" % [pl[1], pl[2]]) if str(pl[2]) != "" else str(pl[1])
		var l2 := _label(sub, 64, Color(1, 1, 1), false, Transform3D(ax.basis, ax.origin + ax.basis.z * 0.03 + Vector3.DOWN * 0.6), 400.0)
		l2.modulate = Color(1.4, 1.4, 1.4)
		l2.pixel_size = minf(0.009, w * 0.85 / (64.0 * 0.62 * sub.length()))
		k += 1


# --------------------------------------------------------------------------------------
# Tunnel
# --------------------------------------------------------------------------------------

func _tunnel(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	var hgt := 6.5
	var name_jp := "灯台トンネル"
	var name_en := "TODAI TUNNEL"
	var dname: String = b.district_at(s)
	if dname != "":
		var parts := dname.split("  ")
		name_jp = parts[0]
		if parts.size() > 1:
			name_en = parts[1]
	var bag := MeshBag.new()
	# portals at both ends
	for end: int in [0, n - 1]:
		var i: int = (s + end) % m
		var out_dir: Vector3 = -b.tans[i] if end == 0 else b.tans[i]
		var w: float = _wall_off(i) + 0.2
		var basis := Basis.looking_at(b.tans[i], Vector3.UP)
		var p: Vector3 = b.pts[i]
		bag.box(b.mat("concrete"), Transform3D(basis, p + Vector3.UP * (hgt + 2.4)), Vector3(w * 2.0 + 6.0, 4.8, 1.6))
		for sd: float in [-1.0, 1.0]:
			bag.box(b.mat("concrete"), Transform3D(basis, p + b.rights[i] * sd * (w + 1.5) + Vector3.UP * (hgt * 0.5)), Vector3(3.0, hgt, 1.6))
		var plate_c := p + Vector3.UP * (hgt + 2.6) + out_dir * 0.85
		var xf := _facing(plate_c, out_dir)
		bag.box(b.mat("sign_back"), xf, Vector3(9.0, 1.9, 0.12))
		var l := _label(name_jp, 110, Color(1, 1, 1), true, xf * Transform3D(Basis(), Vector3(-1.8, 0.0, 0.08)), 500.0)
		l.modulate = Color(1.8, 1.8, 1.8)
		var l2 := _label(name_en, 60, Color(1, 1, 1), false, xf * Transform3D(Basis(), Vector3(2.6, 0.0, 0.08)), 400.0)
		l2.modulate = Color(1.4, 1.4, 1.4)
		# lane-use signals above each lane at the entrance (green arrows)
		if end == 0:
			for sd: float in [-1.0, 1.0]:
				var lc: Vector3 = p + b.rights[i] * sd * b.half_w[i] * 0.45 + Vector3.UP * (hgt - 0.6) + out_dir * 0.9
				var sx := _facing(lc, out_dir)
				bag.box(b.mat("sign_back"), sx, Vector3(1.0, 1.0, 0.3))
				var arrow := _label("↓", 120, Color(0.2, 1.0, 0.35), true, sx * Transform3D(Basis(), Vector3(0, 0, 0.17)), 500.0)
				arrow.pixel_size = 0.008
	# jet fans + emergency bays
	var side := 1.0
	for j in range(20, n - 10):
		var i: int = (s + j) % m
		var basis := Basis.looking_at(b.tans[i], Vector3.UP)
		if j % 35 == 0:
			for sd: float in [-1.0, 1.0]:
				var fc: Vector3 = b.pts[i] + b.rights[i] * sd * 2.6 + Vector3.UP * (hgt - 0.85)
				b.props.add("jetfan", Transform3D(basis * Basis(Vector3.RIGHT, PI * 0.5), fc))
				for e: float in [-1.0, 1.0]:
					b.props.add("fanface", _facing(fc + b.tans[i] * e * 1.82, b.tans[i] * e))
				bag.box(b.mat("dark_metal"), Transform3D(basis, fc + Vector3.UP * 0.7), Vector3(0.1, 0.6, 0.1))
		if j % 45 == 22:
			var w: float = _wall_off(i) + 0.2
			var wall_p := _lat(i, side, w - 0.04)
			var inward: Vector3 = -b.rights[i] * side
			var xf := _facing(wall_p + Vector3.UP * 1.5, inward)
			bag.box(b.lit_panel(Color(0.8, 1.0, 0.85)), xf, Vector3(3.2, 2.4, 0.05))
			bag.box(b.emit(Color(1.0, 0.05, 0.04), 3.0), xf * Transform3D(Basis(), Vector3(2.4, -0.4, 0.1)), Vector3(0.9, 1.0, 0.2))
			bag.box(b.emit(Color(0.1, 0.9, 0.3), 3.5), xf * Transform3D(Basis(), Vector3(0, 1.75, 0.08)), Vector3(2.0, 0.55, 0.1))
			var l := _label("非常口  EXIT", 56, Color(1, 1, 1), true, xf * Transform3D(Basis(), Vector3(0, 1.75, 0.14)), 200.0)
			l.modulate = Color(1.5, 1.5, 1.5)
			var l2 := _label("非常電話  SOS", 48, Color(0.05, 0.3, 0.12), true, xf * Transform3D(Basis(), Vector3(-0.3, 0.6, 0.06)), 120.0)
			l2.modulate = Color(0.05, 0.35, 0.12)
			l2.shaded = false
			var l3 := _label("消火栓", 44, Color(1, 1, 1), true, xf * Transform3D(Basis(), Vector3(2.4, -0.4, 0.22)), 150.0)
			l3.modulate = Color(1.6, 1.6, 1.6)
			side = -side
		if j % 50 == 0:
			bag.flush(root, "tunnel_dress", false, 600.0)
	bag.flush(root, "tunnel_dress", false, 600.0)


# --------------------------------------------------------------------------------------
# Harbour (Shinkai) and the quay shared with the drift venue
# --------------------------------------------------------------------------------------

func _harbor(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	# container stacks on the quay band (left = water side)
	for j in range(4, n - 4, 9):
		var i: int = (s + j) % m
		for row in 3:
			var off: float = _wall_off(i) + 8.0 + row * 3.0
			var p := _lat(i, -1.0, off)
			p.y = 0.0
			if not b.footprint_clear(p, 6.5, 0.5) or _in_water(p, 4.0):
				continue
			_container_stack(p, b.tans[i], rng.randi_range(1, 4))
	# ship-to-shore cranes on the quay edge
	var cranes := 0
	for j in range(30, n - 20, 70):
		var i: int = (s + j) % m
		var p := _lat(i, -1.0, _wall_off(i) + 30.0)
		p.y = 0.0
		if b.layout.has("water_z"):
			p.z = float(b.layout["water_z"]) - 9.0
		if not b.footprint_clear(p, 10.0, 2.0):
			continue
		_sts_crane(p, Vector3(0, 0, 1) if b.layout.has("water_z") else Vector3(1, 0, 0), cranes)
		cranes += 1
	# a big LED screen on a warehouse roof on the city side, facing the oncoming cars
	var isc: int = (s + n / 2) % m
	var ps := _lat(isc, 1.0, _wall_off(isc) + 14.0)
	ps.y = 19.0
	_screen(ps, (-b.tans[isc] - b.rights[isc] * 0.5).normalized(), 16.0, 9.0, "湾岸ナイト", 0.53)
	var pole := MeshBag.new()
	pole.box(b.mat("dark_metal"), Transform3D(Basis(), Vector3(ps.x, 7.0, ps.z)), Vector3(1.0, 14.0, 1.0))
	pole.flush(root, "screen_pole", true, 1400.0)
	# district sign at the harbour entrance
	var i0: int = (s + 6) % m
	var hb := _lat(i0, 1.0, _wall_off(i0) + 2.0)
	var xf := _facing(hb + Vector3.UP * 6.0, -b.tans[i0])
	var bag := MeshBag.new()
	bag.box(b.mat("metal"), Transform3D(Basis(), hb + Vector3.UP * 2.6), Vector3(0.35, 5.2, 0.35))
	bag.box(b.emit(Color(0.02, 0.2, 0.3), 0.8), xf, Vector3(7.5, 2.4, 0.2))
	bag.flush(root, "harbor_sign", false, 600.0)
	var dn: String = b.district_at(i0)
	var parts := dn.split("  ")
	_label(parts[0], 110, Color(0.4, 1.0, 0.9), true, xf * Transform3D(Basis(), Vector3(0, 0.35, 0.12)), 500.0)
	if parts.size() > 1:
		_label(parts[1], 56, Color(1, 1, 1), false, xf * Transform3D(Basis(), Vector3(0, -0.6, 0.12)), 400.0)


func _in_water(p: Vector3, margin: float) -> bool:
	if _water_rect.size.x <= 0.0:
		return false
	return _water_rect.grow(margin).has_point(Vector2(p.x, p.z))


func _container_stack(p: Vector3, along: Vector3, h: int) -> void:
	var cols := [Color(0.55, 0.12, 0.08), Color(0.08, 0.25, 0.45), Color(0.15, 0.4, 0.2), Color(0.6, 0.45, 0.1),
		Color(0.35, 0.35, 0.38), Color(0.12, 0.45, 0.5), Color(0.5, 0.2, 0.35), Color(0.85, 0.85, 0.82)]
	var a := Vector3(along.x, 0, along.z).normalized()
	var basis := Basis(a, Vector3.UP, a.cross(Vector3.UP))         # container long axis = X
	var d40: Dictionary = Kit.prop("container_40")
	var d20: Dictionary = Kit.prop("container_20")
	for k in h:
		var y := k * 2.591
		var flip := Basis(Vector3.UP, PI) if rng.randf() < 0.5 else Basis()
		if rng.randf() < 0.3:
			for e: float in [-1.0, 1.0]:
				b.kit_bat.add("container_20", d20["mesh"], Transform3D(basis * flip, p + a * e * 3.08 + Vector3.UP * y), Color.WHITE, cols[rng.randi() % cols.size()], 200.0, 0, 0.0, 1400.0, true)
		else:
			b.kit_bat.add("container_40", d40["mesh"], Transform3D(basis * flip, p + Vector3.UP * y), Color.WHITE, cols[rng.randi() % cols.size()], 200.0, 0, 0.0, 1400.0, true)
	if h >= 3 and rng.randf() < 0.3:
		b.aircraft_light(p + Vector3.UP * (h * 2.6 + 0.6))


## Ship-to-shore container crane (GLB): legs on the quay, boom out over the water (+Z),
## warning lights blink in the mesh, two real floodlights on the quay below.
func _sts_crane(p: Vector3, to_water: Vector3, idx: int) -> void:
	var z := Vector3(to_water.x, 0, to_water.z).normalized()
	var basis := Basis(Vector3.UP.cross(z), Vector3.UP, z)
	var xf := Transform3D(basis, Vector3(p.x, 0.0, p.z) - z * 9.0)
	var d: Dictionary = Kit.prop("harbor_crane")
	var paint := Color(0.75, 0.16, 0.06) if idx % 2 == 0 else Color(0.12, 0.3, 0.55)
	b.kit_bat.add("harbor_crane", d["mesh"], xf, Color.WHITE, paint, 400.0, 0, 0.0, 3000.0, true)
	var lit := 0
	for a in d["anchors"]:
		var nm := str(a[0])
		var ax: Transform3D = xf * (a[1] as Transform3D)
		if nm.begins_with("light_red"):
			b.aircraft_light(ax.origin)
		elif nm.begins_with("light_white") and lit < 2 and nm in ["light_white_3", "light_white_4"]:
			var sl := SpotLight3D.new()
			sl.light_color = Color(1.0, 0.85, 0.6)
			sl.light_energy = 8.0
			sl.spot_range = 50.0
			sl.spot_angle = 45.0
			sl.transform = ax
			b.fade(sl, 320.0)
			root.add_child(sl)
			lit += 1


func _ferris_wheel(c: Vector3) -> void:
	var R := 38.0
	var hub := c + Vector3.UP * (R + 7.0)
	var normal := Vector3(0.8, 0, -0.6).normalized()
	var frame := Node3D.new()
	frame.name = "FerrisWheel"
	frame.transform = _facing(hub, normal)
	root.add_child(frame)
	# static A-frame legs and a pier platform
	var bag := MeshBag.new()
	var white : StandardMaterial3D = b.std(Color(0.85, 0.86, 0.9), 0.4, 0.5)
	for sz: float in [-1.0, 1.0]:
		for sx: float in [-1.0, 1.0]:
			bag.beam(white, Vector3(sx * 16.0, -(R + 7.0), sz * 5.0), Vector3(0, 0, sz * 2.5), 1.0)
	bag.box(b.mat("concrete"), Transform3D(Basis(), Vector3(0, -(R + 7.0) + 0.6, 0)), Vector3(50.0, 1.2, 24.0))
	bag.flush(frame, "wheel_legs", true, 3000.0)
	# rotating part
	var wheel := Node3D.new()
	frame.add_child(wheel)
	var wb := MeshBag.new()
	var seg := 48
	for side: float in [-1.0, 1.0]:
		var z: float = side * 2.0
		for k in seg:
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			wb.beam(white, Vector3(cos(a0) * R, sin(a0) * R, z), Vector3(cos(a1) * R, sin(a1) * R, z), 0.45)
		for k in 16:
			var a := TAU * k / 16.0
			wb.beam(white, Vector3(0, 0, z), Vector3(cos(a) * R, sin(a) * R, z), 0.22)
	for k in 16:
		var a := TAU * k / 16.0
		var pc := Vector3(cos(a) * R, sin(a) * R, 0)
		wb.box(b.std(Color(0.2, 0.25, 0.3), 0.3, 0.3), Transform3D(Basis(), pc + Vector3.DOWN * 1.6), Vector3(2.0, 2.2, 2.6))
	wb.flush(wheel, "wheel", false, 3000.0)
	# light dots on the rims and spokes (rainbow chase), rotating with the wheel
	var dm := SphereMesh.new()
	dm.radius = 0.35
	dm.height = 0.7
	dm.radial_segments = 6
	dm.rings = 3
	var mat := ShaderMaterial.new()
	mat.shader = DOTS
	mat.set_shader_parameter("mode", 1)
	mat.set_shader_parameter("energy", 4.0)
	mat.set_shader_parameter("speed", 0.12)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = dm
	var xs: Array[Transform3D] = []
	var cs: Array[float] = []
	for side: float in [-1.0, 1.0]:
		for k in 96:
			var a := TAU * k / 96.0
			xs.append(Transform3D(Basis(), Vector3(cos(a) * R, sin(a) * R, side * 2.3)))
			cs.append(float(k) / 96.0)
		for k in 16:
			for q in range(2, 10, 2):
				var a := TAU * k / 16.0
				var r := R * q / 10.0
				xs.append(Transform3D(Basis(), Vector3(cos(a) * r, sin(a) * r, side * 2.3)))
				cs.append(r / R * 0.5)
	mm.instance_count = xs.size()
	for k in xs.size():
		mm.set_instance_transform(k, xs[k])
		mm.set_instance_color(k, Color.WHITE)
		mm.set_instance_custom_data(k, Color(cs[k], 0, 0, 0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wheel.add_child(mmi)
	b.add_spinner(wheel, Vector3(0, 0, 1), 0.045)
	b.aircraft_light(hub + Vector3.UP * (R + 1.0))
	_omni(hub + normal * 6.0 + Vector3.DOWN * R, Color(0.6, 0.5, 1.0), 3.0, 30.0, 900.0)


## Suspension bridge across the bay running along X at depth z (Shinkai), lit cables.
func _bridge_z(z: float, x_a: float, x_b: float) -> void:
	_bridge(Vector3(x_a, 0, z), Vector3(x_b, 0, z))


## Suspension bridge across the water along Z at x (Kaigan).
func _bridge_x(x: float) -> void:
	_bridge(Vector3(x, 0, -500), Vector3(x, 0, 250))


func _bridge(t_a: Vector3, t_b: Vector3) -> void:
	var span := t_a.distance_to(t_b)
	var dir := (t_b - t_a).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var deck_y := 48.0
	var top_y := 150.0
	var side_span := span * 0.45
	var anchor_a := t_a - dir * side_span
	var anchor_b := t_b + dir * side_span
	var bag := MeshBag.new()
	var steel : StandardMaterial3D = b.std(Color(0.55, 0.58, 0.62), 0.4, 0.6)
	var dark : Material = b.mat("concrete_dark")
	# deck
	var total := anchor_a.distance_to(anchor_b)
	var basis := Basis.looking_at(dir, Vector3.UP)
	bag.box(dark, Transform3D(basis, (anchor_a + anchor_b) * 0.5 + Vector3.UP * deck_y), Vector3(30.0, 3.0, total))
	# towers
	for t: Vector3 in [t_a, t_b]:
		for s: float in [-1.0, 1.0]:
			bag.box(steel, Transform3D(basis, t + side * s * 16.0 + Vector3.UP * top_y * 0.5), Vector3(5.0, top_y, 6.0))
		for y: float in [deck_y - 4.0, 95.0, top_y - 6.0]:
			bag.box(steel, Transform3D(basis, t + Vector3.UP * y), Vector3(32.0, 4.0, 4.0))
		b.aircraft_light(t + side * 16.0 + Vector3.UP * (top_y + 1.0))
		b.aircraft_light(t - side * 16.0 + Vector3.UP * (top_y + 1.0))
	# anchorages + approach piers
	for a: Vector3 in [anchor_a, anchor_b]:
		bag.box(b.mat("concrete"), Transform3D(basis, a + Vector3.UP * deck_y * 0.5), Vector3(36.0, deck_y, 30.0))
	var k := 0.0
	while k < total:
		var pp := anchor_a + dir * k
		var ts := (pp - t_a).dot(dir)
		if ts < -20.0 or ts > span + 20.0:
			bag.box(b.mat("concrete"), Transform3D(basis, pp + Vector3.UP * deck_y * 0.5), Vector3(8.0, deck_y, 6.0))
		k += 120.0
	# main cables: parabola in the main span, straight-ish side spans; light dots along
	for s: float in [-1.0, 1.0]:
		var off: Vector3 = side * s * 16.0
		var pts_c: Array[Vector3] = []
		var steps := 60
		for q in steps + 1:
			var u := float(q) / steps
			var p := t_a.lerp(t_b, u) + off
			var sag := 4.0 * u * (1.0 - u)
			p.y = top_y - (top_y - deck_y - 6.0) * sag
			pts_c.append(p)
		var side_a: Array[Vector3] = [anchor_a + off + Vector3.UP * (deck_y + 4.0), t_a + off + Vector3.UP * top_y]
		var side_b: Array[Vector3] = [t_b + off + Vector3.UP * top_y, anchor_b + off + Vector3.UP * (deck_y + 4.0)]
		for seg in [side_a, pts_c, side_b]:
			var arr: Array[Vector3] = seg
			for q in arr.size() - 1:
				bag.beam(steel, arr[q], arr[q + 1], 0.9)
				var L := arr[q].distance_to(arr[q + 1])
				var nd := int(L / 9.0)
				for d in nd:
					var lp := arr[q].lerp(arr[q + 1], float(d) / maxf(nd, 1))
					b.props.add("dot_pulse", Transform3D(Basis(), lp), Color(1.0, 0.95, 0.85), Color((lp - anchor_a).dot(dir) / total, 0, 0, 0))
		# hangers + deck edge lights
		for q in range(1, steps, 2):
			var hp: Vector3 = pts_c[q]
			bag.beam(steel, hp, Vector3(hp.x, deck_y, hp.z), 0.15)
	var e := 0.0
	while e < total:
		for s: float in [-1.0, 1.0]:
			b.props.add("dot_static", Transform3D(Basis(), anchor_a + dir * e + side * s * 15.0 + Vector3.UP * (deck_y + 1.7)), Color(1.0, 0.6, 0.2))
		e += 22.0
	bag.flush(root, "bridge", false, 6000.0)


# --------------------------------------------------------------------------------------
# Drift venue (dock zone)
# --------------------------------------------------------------------------------------

func _dock(run: Array) -> void:
	var s: int = run[0]
	var n: int = run[1]
	# floodlight masts behind the walls, alternating sides
	var side := 1.0
	for j in range(4, n, 22):
		var i: int = (s + j) % m
		var p := _lat(i, side, _wall_off(i) + 1.6)
		p.y = 0.0
		_flood_mast(p, -b.rights[i] * side, j % 44 == 4)
		side = -side
	# clipping-point boards + tyre walls at the corners (outside of the turn)
	var clip := 1
	var j := 0
	while j < n:
		var i: int = (s + j) % m
		if absf(b.curv[i]) > 1.0 / 45.0:
			var apex := i
			var best := 0.0
			var k := j
			while k < n and absf(b.curv[(s + k) % m]) > 1.0 / 60.0:
				var ii: int = (s + k) % m
				if absf(b.curv[ii]) > best:
					best = absf(b.curv[ii])
					apex = ii
				k += 1
			var outs := -signf(b.curv[apex])
			var w: float = _wall_off(apex)
			var bp := _lat(apex, outs, w - 0.05)
			var xf := _facing(bp + Vector3.UP * 0.95, -b.rights[apex] * outs)
			var bag := MeshBag.new()
			bag.box(b.std(Color(0.9, 0.9, 0.88), 0.6), xf, Vector3(2.6, 1.0, 0.04))
			bag.flush(root, "clip_board", false, 300.0)
			var l := _label("C%d" % clip, 120, Color(0.05, 0.05, 0.05), false, xf * Transform3D(Basis(), Vector3(0, 0, 0.03)), 250.0)
			l.modulate = Color(0.9, 0.1, 0.05)
			l.shaded = true
			clip += 1
			# tyre stacks behind the outside wall around the apex
			for q in range(j, k, 1):
				var iq: int = (s + q) % m
				var tp := _lat(iq, outs, _wall_off(iq) + 0.85)
				tp.y = 0.0
				for h in 3:
					b.props.add("tyre", Transform3D(Basis(), tp + Vector3.UP * (0.12 + h * 0.24)))
			j = k + 10
		else:
			j += 1
	# banners on the walls along the straights
	var words := ["海岸ドリフト", "KAIGAN DRIFT", "全開", "限界突破", "夜の埠頭"]
	var wn := 0
	for q in range(30, n, 95):
		var i: int = (s + q) % m
		if absf(b.curv[i]) > 1.0 / 120.0:
			continue
		for sd: float in [-1.0, 1.0]:
			var wp := _lat(i, sd, _wall_off(i) - 0.04)
			var xf := _facing(wp + Vector3.UP * 0.95, -b.rights[i] * sd)
			var bag := MeshBag.new()
			var col: Color = [Color(0.9, 0.1, 0.2), Color(0.05, 0.2, 0.6), Color(0.05, 0.05, 0.05)][wn % 3]
			bag.box(b.std(col, 0.6), xf, Vector3(7.0, 1.0, 0.03))
			bag.flush(root, "banner", false, 300.0)
			var word: String = words[wn % words.size()]
			var l := _label(word, 90, Color(1, 1, 1), word.unicode_at(0) > 255, xf * Transform3D(Basis(), Vector3(0, 0, 0.03)), 300.0)
			l.modulate = Color(1.4, 1.4, 1.4)
			l.shaded = true
			wn += 1
	# containers and cranes on the quay between the track and the water
	if b.layout.has("water_x"):
		var wx: float = b.layout["water_x"]
		var z := -560.0
		while z < 260.0:
			for col_i in 4:
				var p := Vector3(wx - 10.0 - col_i * 3.0, 0, z)
				if b.footprint_clear(p, 7.0, 1.5):
					_container_stack(p, Vector3(0, 0, 1), rng.randi_range(1, 4))
			z += 14.0
		_sts_crane(Vector3(wx - 8.0, 0, -120.0), Vector3(1, 0, 0), 0)
		_sts_crane(Vector3(wx - 8.0, 0, -290.0), Vector3(1, 0, 0), 1)
		_screen(Vector3(wx - 30.0, 22.0, 60.0), Vector3(-0.6, 0, -1), 18.0, 10.0, "海岸ドリフト", 0.37)
	# steam from the drains along the start straight
	for q: int in [12, 40, 70]:
		var i: int = (s + q) % m
		_steam(_lat(i, -1.0, b.half_w[i] - 0.6) + Vector3.UP * 0.02, float(q))


func _flood_mast(p: Vector3, toward: Vector3, light: bool) -> void:
	b.props.add("mast", Transform3D(Basis(), p + Vector3.UP * 9.0))
	var basis := Basis.looking_at((toward + Vector3.DOWN * 0.8).normalized(), Vector3.UP)
	for k in 4:
		b.props.add("flood", Transform3D(basis, p + Vector3.UP * 18.2 + basis.x * (k - 1.5) * 1.0))
	b.add_box_collider(Transform3D(Basis(), p + Vector3.UP * 9.0), Vector3(0.5, 18.0, 0.5))
	if light:
		var sl := SpotLight3D.new()
		sl.light_color = Color(1.0, 0.96, 0.88)
		sl.light_energy = 14.0
		sl.spot_range = 55.0
		sl.spot_angle = 58.0
		sl.spot_attenuation = 0.7
		sl.transform = Transform3D(Basis.looking_at((toward * 0.9 + Vector3.DOWN).normalized(), Vector3.UP), p + Vector3.UP * 18.0)
		b.fade(sl, 320.0)
		root.add_child(sl)
	else:
		_omni(p + Vector3.UP * 15.0 + toward * 6.0, Color(1.0, 0.95, 0.85), 3.0, 26.0, 260.0)


func _judge_tower() -> void:
	# near the hairpin (northernmost sample), on the inside
	var best := 0
	for i in m:
		if b.pts[i].z < b.pts[best].z:
			best = i
	var inside := signf(b.curv[best])
	var p := _lat(best, inside, _wall_off(best) + 26.0)
	p.y = 0.0
	for k in 12:
		if b.footprint_clear(p, 6.0, 1.0):
			break
		p += (p - b.pts[best]).normalized() * 4.0
		p.y = 0.0
	var bag := MeshBag.new()
	var basis := Basis.looking_at((Vector3(b.pts[best].x, 0, b.pts[best].z) - p).normalized(), Vector3.UP)
	bag.box(b.mat("concrete"), Transform3D(basis, p + Vector3.UP * 5.0), Vector3(8.0, 10.0, 8.0))
	bag.box(b.mat("dark_metal"), Transform3D(basis, p + Vector3.UP * 12.4), Vector3(10.0, 4.8, 10.0))
	bag.box(b.mat("concrete_dark"), Transform3D(basis, p + Vector3.UP * 15.0), Vector3(11.0, 0.4, 11.0))
	bag.flush(root, "judge_tower", true, 1500.0)
	var q := QuadMesh.new()
	q.size = Vector2(9.6, 3.6)
	var mat := ShaderMaterial.new()
	mat.shader = WINDOWS
	for f in 4:
		var rot := Basis(Vector3.UP, f * PI * 0.5)
		var nb := basis * rot
		var mi := _mi(q, mat, Transform3D(nb, p + Vector3.UP * 12.4 + nb.z * 5.02))
		mi.set_instance_shader_parameter("n_win", 6.0)
		mi.set_instance_shader_parameter("seed", float(f))
	var xf := _facing(p + Vector3.UP * 17.2 - basis.z * 5.6, -basis.z)
	_label("審査席  JUDGES", 110, Color(1.0, 0.85, 0.2), true, xf, 900.0)
	b.aircraft_light(p + Vector3.UP * 16.0)


# --------------------------------------------------------------------------------------
# Start / finish gantry
# --------------------------------------------------------------------------------------

func _start_gantry() -> void:
	var i := int(float(b.layout.get("start_offset", 40.0)) / STEP) % m
	var w: float = _wall_off(i) + 0.6
	var p: Vector3 = b.pts[i]
	var basis := Basis.looking_at(b.tans[i], Vector3.UP)
	var toward: Vector3 = -b.tans[i]
	var bag := MeshBag.new()
	var truss : StandardMaterial3D = b.std(Color(0.12, 0.12, 0.14), 0.4, 0.7)
	for s: float in [-1.0, 1.0]:
		var foot: Vector3 = p + b.rights[i] * s * w
		bag.box(truss, Transform3D(basis, foot + Vector3.UP * 4.5), Vector3(0.9, 9.0, 0.9))
		b.add_box_collider(Transform3D(basis, foot + Vector3.UP * 4.5), Vector3(0.9, 9.0, 0.9))
	bag.box(truss, Transform3D(basis, p + Vector3.UP * 9.2), Vector3(w * 2.0 + 1.0, 1.4, 1.2))
	# checkered stripe on the road
	var cells := int(b.half_w[i] * 2.0 / 1.0)
	for c in cells:
		for r in 2:
			var x: float = -b.half_w[i] + c * 1.0 + 0.5
			var col_mat: Material = b.mat("white_paint") if (c + r) % 2 == 0 else b.mat("wall_paint2")
			var cp: Vector3 = p + b.rights[i] * x + b.tans[i] * (r - 0.5) + Vector3.UP * 0.03
			bag.box(col_mat, Transform3D(basis, cp), Vector3(1.0, 0.01, 1.0))
	bag.flush(root, "start_gantry", true, 1200.0)
	_screen(p + Vector3.UP * 11.3 + toward * 0.1, toward, minf(w * 1.6, 16.0), 3.2, str(b.layout.get("name", "")).to_upper(), 0.77)
	# start lights
	for k in 5:
		var lp: Vector3 = p + b.rights[i] * (k - 2) * 0.9 + Vector3.UP * 8.3 + toward * 0.7
		b.props.add("dot_static", Transform3D(Basis(), lp), Color(1.0, 0.08, 0.05))
	var dn: String = b.district_at(i)
	if dn != "":
		var l := _label(dn, 80, Color(0.6, 0.9, 1.0), true, _facing(p + Vector3.UP * 8.2 + toward * 0.62 + b.rights[i] * (w * 0.55), toward), 500.0)
		l.pixel_size = 0.009


# --------------------------------------------------------------------------------------
# Road character: chevrons on hard corners, brake text, manholes
# --------------------------------------------------------------------------------------

func _corners() -> void:
	var drift: bool = b.layout.get("venue", "") == "drift"
	var th := 1.0 / 30.0 if drift else 1.0 / 55.0
	var j := 0
	var seed := 0.0
	while j < m:
		if absf(b.curv[j]) < th:
			j += 1
			continue
		var k := j
		var best := 0.0
		var apex := j
		while k < m and absf(b.curv[k]) > th * 0.6:
			if absf(b.curv[k]) > best:
				best = absf(b.curv[k])
				apex = k
			k += 1
		var turn := signf(b.curv[apex])      # +1 right turn
		var outs := -turn
		if b.zones[apex] != "tunnel":
			for q in range(j - 6, k + 2, 4):
				var i := (q + m) % m
				if b.edge_open(i, outs):
					continue
				var w: float = _wall_off(i)
				var z: String = b.zones[i]
				var y := 1.9
				if z in ["highway", "harbor"]:
					w += 0.15
					y = 1.75
				elif z == "dock":
					w += 0.2
					y = 2.15
				else:
					w -= 0.2
					b.props.add("post", Transform3D(Basis(), _lat(i, outs, w) + Vector3.UP * 0.95))
				var p := _lat(i, outs, w) + Vector3.UP * y
				var nrm: Vector3 = (-b.tans[i] - b.rights[i] * outs * 0.35).normalized()
				b.props.add("chevron", _facing(p, nrm), Color.WHITE, Color(turn, seed, 0.0, 0))
				seed += 0.21
		# slow-down text on the approach (city tracks only)
		if not drift and best > 1.0 / 40.0:
			var ia := (j - 30 + m) % m
			if b.zones[ia] in ["street", "avenue", "harbor"]:
				b.road_text(labels, Tracks.ROAD_TEXT["brake"], b.pts[ia] - b.rights[ia] * b.half_w[ia] * 0.5, b.tans[ia], 0.9)
				b.road_text(labels, Tracks.ROAD_TEXT["brake"], b.pts[ia] + b.rights[ia] * b.half_w[ia] * 0.5, b.tans[ia], 0.9)
		j = k + 1


func _manholes() -> void:
	for i in range(7, m, 17):
		var z: String = b.zones[i]
		if z in ["highway", "tunnel"] or b.pts[i].y > 1.0:
			continue
		var lat := rng.randf_range(-b.half_w[i] + 1.5, b.half_w[i] - 1.5)
		var p: Vector3 = b.pts[i] + b.rights[i] * lat + Vector3.UP * 0.02
		b.props.add("manhole", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))


# --------------------------------------------------------------------------------------
# Landmarks: Shinkai Tower, distant skyline
# --------------------------------------------------------------------------------------

## Original landmark: a slender triangular lattice tower with a slight twist, two lit
## observation rings and an antenna; its LED leg lines run a slow colour chase.
func _tower(c: Vector3) -> void:
	var bag := MeshBag.new()
	var steel : StandardMaterial3D = b.std(Color(0.3, 0.32, 0.36), 0.4, 0.7)
	var H := 230.0
	var levels := 24
	var legs: Array = [[], [], []]
	for k in levels + 1:
		var u := float(k) / levels
		var y := u * H
		var r: float = lerpf(26.0, 5.0, pow(u, 0.8))
		var tw := u * 0.9
		for L in 3:
			var a := TAU * L / 3.0 + tw
			legs[L].append(c + Vector3(cos(a) * r, y, sin(a) * r))
	for L in 3:
		var leg: Array = legs[L]
		for k in levels:
			bag.beam(steel, leg[k], leg[k + 1], 1.6 - float(k) / levels)
			var other: Array = legs[(L + 1) % 3]
			if k % 2 == 0:
				bag.beam(steel, leg[k], other[k], 0.5)
				bag.beam(steel, leg[k], other[k + 1], 0.35)
			# LED line along the leg
			var nd := 6
			for d in nd:
				var lp: Vector3 = (leg[k] as Vector3).lerp(leg[k + 1], float(d) / nd)
				b.props.add("tower_dot", Transform3D(Basis(), lp + (lp - Vector3(c.x, lp.y, c.z)).normalized() * 0.9),
					Color.WHITE, Color(lp.y / H, 0, 0, 0))
	# observation rings
	for ring in [[165.0, 13.0, 7.0], [205.0, 8.5, 4.0]]:
		var y: float = ring[0]
		var r: float = ring[1]
		var h: float = ring[2]
		var cyl := CylinderMesh.new()
		cyl.top_radius = r
		cyl.bottom_radius = r * 0.92
		cyl.height = h
		cyl.radial_segments = 24
		_mi(cyl, b.std(Color(0.08, 0.09, 0.12), 0.2, 0.6), Transform3D(Basis(), c + Vector3.UP * y))
		var band := CylinderMesh.new()
		band.top_radius = r + 0.08
		band.bottom_radius = r + 0.08
		band.height = h * 0.4
		band.radial_segments = 24
		band.cap_top = false
		band.cap_bottom = false
		_mi(band, b.emit(Color(0.55, 0.85, 1.0), 2.6), Transform3D(Basis(), c + Vector3.UP * (y + h * 0.05)))
	bag.beam(steel, c + Vector3.UP * H, c + Vector3.UP * (H + 45.0), 1.0)
	bag.flush(root, "tower", false, 8000.0)
	b.aircraft_light(c + Vector3.UP * (H + 46.0))
	b.aircraft_light(c + Vector3.UP * 212.0 + Vector3(8.5, 0, 0))
	b.aircraft_light(c + Vector3.UP * 212.0 - Vector3(8.5, 0, 0))
	_label("新海タワー", 400, Color(0.6, 0.9, 1.0), true, Transform3D(Basis(), c + Vector3.UP * 178.0 + Vector3(0, 0, 13.4)), 4000.0).pixel_size = 0.03


## Far towers (kit tower LOD1, scaled up a little) with aviation lights and a few giant words.
func _distant_skyline(centre: Vector3, spread: float, count: int) -> void:
	var signs := 0
	for k in count:
		var p := centre + Vector3(rng.randf_range(-spread, spread), 0, rng.randf_range(-spread, spread))
		p.y = 0.0
		if not b.clear_of_road(p, 160.0) or _in_water(p, 30.0) or b.in_keepout(p, 30.0):
			continue
		var id := "tower_glass" if rng.randf() < 0.5 else "tower_hotel"
		var d: Dictionary = Kit.building(id)
		if d.get("lod1") == null:
			continue
		var sc := rng.randf_range(1.05, 1.6)
		var to_track := (b.landmarks.get("heli_center", Vector3.ZERO) as Vector3) - p
		to_track.y = 0.0
		var basis := Basis.looking_at(-to_track.normalized().rotated(Vector3.UP, rng.randf_range(-0.6, 0.6)), Vector3.UP).scaled(Vector3(sc, sc, sc))
		var xf := Transform3D(basis, p)
		var h: float = float(d["h"]) * sc
		var w: float = float(d["fw"]) * sc
		b.placements.append({"kind": "far_tower", "zone": "", "id": id, "xf": xf, "size": Vector3(w, h, float(d["fd"]) * sc), "i": -1, "side": 0.0})
		var tint: Color = [Color(0.7, 0.75, 0.85), Color(0.85, 0.85, 0.9), Color(0.55, 0.58, 0.65)][k % 3]
		b.kit_bat.add("far_" + id, d["lod1"], xf, Color(tint.r, tint.g, tint.b, rng.randf_range(0.5, 0.7)), Color(rng.randf(), 0.0, rng.randf(), 0), 1200.0, 0, 0.0, 9000.0)
		b.aircraft_light(p + Vector3.UP * (h + 2.0) + basis.x.normalized() * w * 0.35)
		b.aircraft_light(p + Vector3.UP * (h + 2.0) - basis.x.normalized() * w * 0.35)
		if signs < 3 and rng.randf() < 0.5:
			signs += 1
			var crown: Color = [Color(0.2, 0.8, 1.0), Color(1.0, 0.2, 0.6), Color(1.0, 0.85, 0.4), Color(0.6, 0.3, 1.0)][k % 4]
			var word: String = Tracks.SCREEN_WORDS[rng.randi() % Tracks.SCREEN_WORDS.size()]
			var lab := _label(word, 400, crown, word.unicode_at(0) > 255, _facing(p + Vector3.UP * (h - 24.0) + to_track.normalized() * (float(d["fd"]) * sc * 0.55), to_track), 5000.0)
			lab.pixel_size = w / 3000.0
