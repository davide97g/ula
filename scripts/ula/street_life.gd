extends Node
## Dresses every streamed tile of Le Alte so no corner is bare: graffiti tags, stencils and
## stickers on street-facing walls, big murals on blank walls, gig / festival posters, wall
## grime; festoons of pennants and string lights across the lively streets; and the cricket
## match at Parco Don Milani. Deterministic per building (seeded by OSM id): the same wall
## always carries the same piece. Instanced (one MultiMesh per texture per tile) for the web.

const TAGS := ["tag_00", "tag_01", "tag_02", "tag_03", "tag_04", "tag_05", "tag_06", "tag_07", "tag_08",
	"tag_09", "tag_10", "tag_11"]
const PIECES := ["piece_00", "piece_01", "piece_02", "piece_03"]
const STICKERS := ["stencil_00", "stencil_01", "stencil_02", "stencil_03"]
const DIR := "res://assets/graffiti/%s.png"
## Streets with festoons (pennants by day, string lights at night).
const FESTIVE := ["Piazza San Paolo", "Viale Trieste", "Viale della Stazione", "Via Pietro Ceccato",
	"Viale Pietro Ceccato", "Via Battaglia", "Viale Milano", "Via Giuseppe Verdi", "Via Gioacchino Rossini",
	"Via Alessandro Volta", "Corso Matteotti Giacomo"]
const PENNANT := ["#ff2a6a", "#ffd23f", "#25c8ff", "#3cff6e", "#ff6a1a", "#c32bff", "#f4f4f2", "#006a4e", "#f42a41"]
## Posters: [headline, line 2, colour]. Events of the neighbourhood (some real, some playful).
const POSTERS := [
	["SAGRA DI SAN PAOLO", "fine giugno · Piazza San Paolo", "#ffd23f"],
	["ALTE CRICKET CUP", "domenica · Parco Don Milani", "#3cff6e"],
	["MERCATINO VINTAGE", "in piazza · roba d'altri tempi", "#ff6a1a"],
	["AFRO NIGHT", "sabato · dj set fino all'alba", "#c32bff"],
	["CECCATO 1937", "mostra · la storia del villaggio", "#f4f4f2"],
	["TORNEO DI CALCETTO", "iscrizioni al bar", "#25c8ff"],
	["BOLLYWOOD NIGHT", "film all'aperto · porta la sedia", "#ff2a6a"],
	["CORSO DI ITALIANO", "gratis · martedì e giovedì", "#f4f4f2"],
	["RAP CONTEST LE ALTE", "freestyle · open mic", "#ffd23f"],
	["CERCASI CANTANTE", "band cerca voce · zona Alte", "#ff6a1a"],
	["FESTA DEL QUARTIERE", "musica, cibo da tutto il mondo", "#3cff6e"],
	["AFFITTASI", "bilocale · no perditempo", "#f4f4f2"],
]
const GRIME := "res://assets/graffiti/wall_grime.png"

var game: Node3D
var _tex := {}
var _mat := {}
var _quad: QuadMesh
var _tiles := {}               ## key -> Node3D
var _festoons: Array = []      ## [MeshInstance3D bulbs] toggled at night
var _cricket_done := false
var _night := false
var _t := 0.0


func start() -> void:
	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	var w: Node3D = game.ow.world
	w.tile_added.connect(_on_tile)
	for k: Vector2i in w.tiles.keys():
		_on_tile(k, Rect2())


func debug_line() -> String:
	return "tiles %d" % _tiles.size()


func _texture(name: String) -> Texture2D:
	if not _tex.has(name):
		var p := DIR % name
		_tex[name] = load(p) if ResourceLoader.exists(p) else null
	return _tex[name]


func _material(name: String) -> StandardMaterial3D:
	if _mat.has(name):
		return _mat[name]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _texture(name)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.9
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.cull_mode = BaseMaterial3D.CULL_BACK
	_mat[name] = m
	return m


func _on_tile(key: Vector2i, _r: Rect2) -> void:
	var w: Node3D = game.ow.world
	var src = w.tiles.get(key)
	if src == null or not is_instance_valid(src.node):
		return
	if src.node.has_node("StreetLife"):
		return
	var root := Node3D.new()
	root.name = "StreetLife"
	src.node.add_child(root)
	var buckets := {}           ## texture -> Array[Transform3D]
	var posters: Array = []
	for b: Dictionary in src.doc.get("buildings", []):
		_dress_building(b, buckets, posters)
	for tex: String in buckets:
		var xs: Array = buckets[tex]
		if xs.is_empty() or _texture(tex) == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _quad
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _material(tex)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 260.0 if tex.begins_with("piece") else 150.0
		root.add_child(mmi)
	for p: Array in posters:
		_poster(root, p[0], p[1])
	_festoon_tile(root, src)
	_tiles[key] = root
	if not _cricket_done:
		_cricket()


## One building: walls facing a street get art, deterministically.
func _dress_building(b: Dictionary, buckets: Dictionary, posters: Array) -> void:
	var pts: Array = b.get("pts", [])
	if pts.size() < 3:
		return
	var w: Node3D = game.ow.world
	var h: float = float(b.get("height")) if b.get("height") != null else 7.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(b.get("id", 0)) * 7919 + 17
	var cx := 0.0
	var cz := 0.0
	for q: Array in pts:
		cx += float(q[0])
		cz += float(q[1])
	cx /= pts.size()
	cz /= pts.size()
	var n := pts.size()
	for i in n:
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var c := Vector2(float(pts[(i + 1) % n][0]), float(pts[(i + 1) % n][1]))
		var L := a.distance_to(c)
		if L < 4.0:
			continue
		var t := (c - a) / L
		var nrm := Vector2(t.y, -t.x)
		var m := (a + c) * 0.5
		if (m - Vector2(cx, cz)).dot(nrm) < 0.0:
			nrm = -nrm
		var probe := m + nrm * 3.0
		var clear: float = w.road_clearance(probe.x, probe.y, true)
		if clear > 7.0:
			continue   # back walls / courtyards stay clean
		var roll := rng.randf()
		var ground: float = game.ow.height(m.x + nrm.x * 0.8, m.y + nrm.y * 0.8)
		var basis := Basis.looking_at(-Vector3(nrm.x, 0, nrm.y), Vector3.UP)   # +Z out of the wall
		var base := Vector3(m.x + nrm.x * 0.05, ground, m.y + nrm.y * 0.05)
		if L > 11.0 and h >= 6.0 and roll < 0.12:
			var pw := minf(L * 0.7, 9.0)
			var tex: String = PIECES[rng.randi() % PIECES.size()]
			var along := rng.randf_range(-(L - pw) * 0.4, (L - pw) * 0.4)
			var o := base + Vector3(t.x, 0, t.y) * along + Vector3.UP * (pw * 0.25 + 0.6)
			_add(buckets, tex, Transform3D(basis.scaled(Vector3(pw, pw * 0.5, 1.0)), o))
		elif roll < 0.42:
			var tw := rng.randf_range(1.6, 3.2)
			var tex: String = TAGS[rng.randi() % TAGS.size()]
			var along := rng.randf_range(-(L - tw) * 0.45, (L - tw) * 0.45)
			var o := base + Vector3(t.x, 0, t.y) * along + Vector3.UP * rng.randf_range(0.9, 1.9)
			var rot := Basis(Vector3(0, 0, 1), rng.randf_range(-0.08, 0.08))
			_add(buckets, tex, Transform3D((basis * rot).scaled(Vector3(tw, tw * 0.5, 1.0)), o))
		elif roll < 0.52:
			var sw := rng.randf_range(0.35, 0.7)
			var tex: String = STICKERS[rng.randi() % STICKERS.size()]
			var o := base + Vector3(t.x, 0, t.y) * rng.randf_range(-L * 0.4, L * 0.4) + Vector3.UP * rng.randf_range(1.0, 1.8)
			_add(buckets, tex, Transform3D(basis.scaled(Vector3(sw, sw, 1.0)), o))
		elif roll < 0.6 and posters.size() < 4:
			var o := base + Vector3(t.x, 0, t.y) * rng.randf_range(-L * 0.35, L * 0.35) + Vector3.UP * 1.55
			posters.append([Transform3D(basis, o), POSTERS[rng.randi() % POSTERS.size()]])
		if roll > 0.3 and roll < 0.75 and L > 6.0:
			var gw := minf(L * 0.8, 8.0)
			var o := base + Vector3.UP * 1.3 + Vector3(nrm.x, 0, nrm.y) * -0.01
			_add(buckets, "__grime", Transform3D(basis.scaled(Vector3(gw, 2.6, 1.0)), o))


func _add(buckets: Dictionary, tex: String, xf: Transform3D) -> void:
	if tex == "__grime":
		tex = "wall_grime"
	if not buckets.has(tex):
		buckets[tex] = []
	buckets[tex].append(xf)


func _poster(root: Node3D, xf: Transform3D, p: Array) -> void:
	var node := Node3D.new()
	root.add_child(node)
	node.global_transform = xf
	var bg := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.9, 1.25)
	bg.mesh = qm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(p[2]).darkened(0.1)
	bg.material_override = m
	bg.position.z = 0.03
	bg.visibility_range_end = 70.0
	node.add_child(bg)
	var l := Label3D.new()
	l.text = str(p[0]).replace(" ", "\n")
	l.font = load("res://assets/fonts/ula/Bungee-Regular.ttf")
	l.font_size = 56
	l.pixel_size = 0.0032
	l.modulate = Color("#111111") if Color(p[2]).get_luminance() > 0.5 else Color("#f4f4f2")
	l.outline_size = 0
	l.position = Vector3(0, 0.18, 0.04)
	l.double_sided = false
	l.visibility_range_end = 45.0
	node.add_child(l)
	var s := Label3D.new()
	s.text = str(p[1])
	s.font = load("res://assets/fonts/ula/PermanentMarker-Regular.ttf")
	s.font_size = 32
	s.pixel_size = 0.0022
	s.width = 380
	s.autowrap_mode = TextServer.AUTOWRAP_WORD
	s.modulate = l.modulate
	s.outline_size = 0
	s.position = Vector3(0, -0.42, 0.04)
	s.double_sided = false
	s.visibility_range_end = 25.0
	node.add_child(s)


## Pennant lines across the lively streets every ~30 m (bulbs lit at night).
func _festoon_tile(root: Node3D, src) -> void:
	var tris := []
	var bulbs := []
	for r in src.roads:
		if r.dead or r.water or not (r.name in FESTIVE):
			continue
		var acc := 0.0
		for i in range(1, r.pts.size()):
			var a: Vector2 = r.pts[i - 1]
			var b: Vector2 = r.pts[i]
			var L := a.distance_to(b)
			acc += L
			if acc < 30.0:
				continue
			acc = 0.0
			var t := (b - a).normalized()
			var nrm := Vector2(-t.y, t.x)
			var half: float = r.width * 0.5 + 1.6
			var p0: Vector2 = b - nrm * half
			var p1: Vector2 = b + nrm * half
			var y0: float = game.ow.height(p0.x, p0.y) + 5.6
			var y1: float = game.ow.height(p1.x, p1.y) + 5.6
			var seg := 18
			for k in seg:
				var f := (k + 0.5) / seg
				var q: Vector2 = p0.lerp(p1, f)
				var sag := sin(f * PI) * 0.9
				var y := lerpf(y0, y1, f) - sag
				var basis := Basis.looking_at(Vector3(t.x, 0, t.y), Vector3.UP)
				tris.append([Transform3D(basis.scaled(Vector3(0.32, 0.42, 1.0)), Vector3(q.x, y - 0.2, q.y)), k])
				if k % 2 == 0:
					bulbs.append(Vector3(q.x, y + 0.02, q.y))
	if tris.is_empty():
		return
	var tri := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0.5, 0), Vector3(0.5, 0.5, 0), Vector3(0, -0.5, 0)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = tri
	mm.instance_count = tris.size()
	for i in tris.size():
		mm.set_instance_transform(i, tris[i][0])
		mm.set_instance_color(i, Color(PENNANT[(int(tris[i][1]) + i / 18) % PENNANT.size()]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 220.0
	root.add_child(mmi)
	var sp := SphereMesh.new()
	sp.radius = 0.07
	sp.height = 0.14
	sp.radial_segments = 6
	sp.rings = 3
	var bm := MultiMesh.new()
	bm.transform_format = MultiMesh.TRANSFORM_3D
	bm.mesh = sp
	bm.instance_count = bulbs.size()
	for i in bulbs.size():
		bm.set_instance_transform(i, Transform3D(Basis(), bulbs[i]))
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bm
	var em := StandardMaterial3D.new()
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	em.albedo_color = Color(1.0, 0.85, 0.55) * 2.2
	bmi.material_override = em
	bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bmi.visibility_range_end = 260.0
	bmi.visible = _night
	root.add_child(bmi)
	_festoons.append(bmi)


## Sunday cricket at Parco Don Milani (the Bangladeshi community's game in Le Alte).
func _cricket() -> void:
	var pl: Dictionary = {}
	for q: Dictionary in game.sys("places").places if game.sys("places") else []:
		if str(q.get("name", "")).contains("Don Milani") and q.category == "park":
			pl = q
	if pl.is_empty():
		return
	var c := Vector3(float(pl.x), 0, float(pl.z))
	if not game.ow.ready_at(c):
		return
	_cricket_done = true
	var root := Node3D.new()
	root.name = "Cricket"
	add_child(root)
	c.y = game.ow.height(c.x, c.z)
	root.global_position = c
	var pitch := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(3.0, 0.04, 20.0)
	pitch.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#b8a07a")
	pitch.material_override = m
	pitch.position.y = 0.02
	root.add_child(pitch)
	for end in [-9.5, 9.5]:
		for k in 3:
			var st := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.025
			cm.bottom_radius = 0.025
			cm.height = 0.72
			st.mesh = cm
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color("#e9dcc3")
			st.material_override = sm
			st.position = Vector3((k - 1) * 0.11, 0.36, end)
			root.add_child(st)
	var peds: Node = game.sys("peds")
	if peds == null:
		return
	var spots := [Vector3(0, 0, 10.6), Vector3(0.4, 0, -8.2), Vector3(0, 0, -11.5), Vector3(-9, 0, 2), Vector3(10, 0, -4),
		Vector3(-6, 0, 14), Vector3(7, 0, 12), Vector3(-12, 0, -10), Vector3(13, 0, 6), Vector3(3, 0, 18)]
	var lines := ["Fuori! Era fuori di un metro!", "Domenica rivincita contro quelli di Arzignano.",
		"Sei! Palla in mezzo alla strada!", "Qua a cricket non ci batte nessuno.", "Vieni a giocare? Ci manca uno."]
	for i in spots.size():
		var pos: Vector3 = root.global_transform * spots[i]
		pos.y = game.ow.height(pos.x, pos.z)
		var p = peds.make_ped(pos, c - pos, {"skin": ["#a0663f", "#7a4a2c", "#c68f63"][i % 3], "top": "#f4f4f2" if i < 6 else "#1f6b3a",
			"top2": "#1f6b3a", "pants": "#f4f4f2" if i < 6 else "#2a2c31", "shoes": "#f4f4f2", "hair": "#120d0a",
			"hat": "cap" if i % 3 == 0 else "none", "hoodie": false, "build": 1.0, "height": 1.0, "chain": false})
		p.mode = "hang"
		p.keep = true
		p.face_to = c
		p.line = lines[i % lines.size()]


func _process(delta: float) -> void:
	_t += delta
	if int(_t) == int(_t - delta):
		return
	var night: bool = game.time_name() != "giorno"
	if night != _night:
		_night = night
		for b in _festoons:
			if is_instance_valid(b):
				b.visible = night
	_festoons = _festoons.filter(func(b: Variant) -> bool: return is_instance_valid(b))
	if not _cricket_done and int(_t) % 3 == 0:
		_cricket()
