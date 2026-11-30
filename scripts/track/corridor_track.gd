extends Node3D
## A race on the real roads between Montecchio Maggiore and Vicenza.
##
## The town comes from OpenStreetMap, baked into 400 m tiles (tools/map/, data/map/) and built
## by ciamioncino's world builder (scripts/geo/osm_world.gd), streamed in around the cars and
## ahead along the route. The race itself follows one route of data/map/routes.json: its
## centre line is exposed with the same interface as track_builder.gd (pts, tans, rights,
## half_w, dists, racing_line, line_speed, nearest_sample, start_transform…) so race.gd,
## the AI, the HUD minimap and the drift scorer work unchanged.
##
## The course is fenced by visible site fences well away from the road (FENCE_GAP, wider at
## junctions and roundabouts, so a roundabout can be taken either way and the side streets
## are there to cut through); only bridges keep a wall at the parapet. Off the tarmac a car
## runs at about 0.75x (surface_at / car.offroad).
##
##   var t := CorridorTrack.new(); add_child(t); await t.build("montecchio-vicenza")

signal loading(fraction: float, label: String)

const OsmWorld := preload("res://scripts/geo/osm_world.gd")
const OsmTiles := preload("res://scripts/geo/osm_tiles.gd")
const ROUTES := "res://data/map/routes.json"
const MANIFEST := "res://data/map/manifest.json"
const TILES := "res://data/map/tiles/%s.json.gz"

const STEP := 2.0                ## metres between centre-line samples
const WALL_PAD := 1.9            ## wall this far outside the road edge (sidewalk)
const WALL_H := 3.0
const FENCE_GAP := 16.0          ## fence this far past the road edge…
const FENCE_GAP_JUNCTION := 34.0 ## …and this far near roundabouts / tight junctions
const FENCE_H := 1.35
const NEAR := 460.0              ## tiles within this of the player are kept built
const AHEAD := 1100.0            ## …and along the route this far ahead of the leader
const DROP := 900.0              ## tiles farther than this from every car are dropped
const START_AHEAD := 700.0       ## built before the countdown

var pts: PackedVector3Array = []
var tans: PackedVector3Array = []
var rights: PackedVector3Array = []
var half_w: PackedFloat32Array = []
var dists: PackedFloat32Array = []
var curv: PackedFloat32Array = []
var streets: PackedStringArray = []
var road_hw: PackedFloat32Array = []   ## real half width of the road (no corner allowance)
var zones: PackedStringArray = []      ## "highway" (the Statale), "avenue", "street": traffic speeds
const STATALE := ["Via Verona", "Via Tavernelle", "Via Olmo", "Via Ponte Storto", "Strada Padana verso Verona"]
var racing_line: PackedVector3Array = []
var line_speed: PackedFloat32Array = []
var usable_l: PackedFloat32Array = []
var usable_r: PackedFloat32Array = []
var length := 0.0
var layout := {}
var track_id := ""
var route := {}
var landmarks := {}
var rail_paths: Array = []
var junctions: Array = []
var traffic: Node = null
var world: Node3D
var watch: Array = []            ## Node3D cars the streamer keeps the town around
var closed := false              ## circuit: indices wrap, lap logic in race.gd

var _grid := {}
var _bridge := PackedByteArray()
var _curv_s := PackedFloat32Array()
var _manifest := {}
var _want := {}                  ## key string -> true while queued / building
var _queue: Array[String] = []
var _streaming := false
var _building := ""
var _t := 0.0
var _log := "--stream-log" in OS.get_cmdline_user_args()


func build(route_id: String) -> void:
	track_id = route_id
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROUTES))
	route = all.routes[route_id]
	_manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	closed = bool(route.get("closed", false))
	layout = {"start_offset": 30.0, "closed": closed, "mood": "vicenza", "venue": "",
		"name": route.name, "desc": route.get("desc", ""), "ai_lat_acc": 10.5, "kind": str(route.get("kind", "sprint"))}
	world = OsmWorld.new()
	world.name = "Town"
	add_child(world)
	world.elev.setup(float(_manifest.center.lat), float(_manifest.center.lon), OsmTiles.SIZE)
	# Relief for the whole route first, so the centre line has its real heights.
	var flat := PackedVector2Array()
	for p: Array in route.pts:
		flat.append(Vector2(p[0], p[1]))
	if closed and flat[0].distance_to(flat[flat.size() - 1]) < 1.0:
		flat.remove_at(flat.size() - 1)
	var bb := Rect2(flat[0], Vector2.ZERO)
	for p in flat:
		bb = bb.expand(p)
	loading.emit(0.02, "Rilievo")
	await world.elev.ensure(bb.grow(OsmTiles.SIZE), bb.grow(OsmTiles.SIZE * 6))
	_sample(flat, route.get("widths", []), route.get("streets", []), route.get("bridges", []))
	_compute_racing_line()
	_build_walls()
	world.keepout = in_course
	# First tiles: everything near the start and a stretch ahead.
	var first: Array = []
	for k in _keys_for(pts[0], START_AHEAD, 0):
		first.append(_load_tile(k))
	first = first.filter(func(d: Variant) -> bool: return d is Dictionary)
	var n := first.size()
	world.progress.connect(func(f: float, label: String) -> void: loading.emit(0.05 + f * 0.95, label))
	await world.build_tiled(_manifest, first)
	for d: Dictionary in first:
		_want[str(d.tile)] = true
	print("corridor: %s %.1f km, %d samples, %d first tiles" % [route_id, length / 1000.0, pts.size(), n])
	loading.emit(1.0, "Pronto")


# --------------------------------------------------------------------------------------
# Centre line
# --------------------------------------------------------------------------------------

func _sample(flat: PackedVector2Array, widths: Array, names: Array, bridges: Array = []) -> void:
	# Resample the 4 m route to STEP, smoothing corners a little (real junctions are sharp).
	var raw := flat
	var n0 := raw.size()
	for _it in 3:
		var sm := PackedVector2Array(raw)
		for i in n0:
			if not closed and (i == 0 or i == n0 - 1):
				continue
			sm[i] = raw[i] * 0.5 + (raw[(i - 1 + n0) % n0] + raw[(i + 1) % n0]) * 0.25
		raw = sm
	if closed:
		raw.append(raw[0])
	var acc := 0.0
	var src_i := 0
	pts.clear()
	var s := 0.0
	var total := 0.0
	var cum := PackedFloat32Array([0.0])
	for i in range(1, raw.size()):
		total += raw[i].distance_to(raw[i - 1])
		cum.append(total)
	while s <= total - (STEP * 0.5 if closed else 0.0):
		while src_i + 1 < raw.size() - 1 and cum[src_i + 1] < s:
			src_i += 1
		var seg := maxf(cum[src_i + 1] - cum[src_i], 0.001)
		var p2 := raw[src_i].lerp(raw[src_i + 1], clampf((s - cum[src_i]) / seg, 0.0, 1.0))
		var y: float = world.elev.height(p2.x, p2.y)
		pts.append(Vector3(p2.x, y, p2.y))
		var wi := clampi(int(s / 4.0), 0, maxi(widths.size() - 1, 0))
		half_w.append(float(widths[wi]) * 0.5 if widths.size() > 0 else 4.0)
		streets.append(str(names[wi]) if names.size() > 0 else "")
		_bridge.append(1 if bridges.size() > wi and int(bridges[wi]) == 1 else 0)
		s += STEP
	var m := pts.size()
	# Bridges: a straight deck between the abutments instead of the river valley below.
	var bi := 0
	while bi < m:
		if _bridge[bi] == 1:
			var a := maxi(bi - 3, 0)
			var b := bi
			while b < m and _bridge[b] == 1:
				b += 1
			b = mini(b + 3, m - 1)
			for k in range(a, b + 1):
				pts[k].y = maxf(lerpf(pts[a].y, pts[b].y, float(k - a) / maxf(b - a, 1)), pts[k].y)
			bi = b + 1
		else:
			bi += 1
	# Smooth heights (DEM steps) and widths (a class change is not a wall jump).
	for _it in 6:
		var ys := PackedFloat32Array()
		var hs := PackedFloat32Array()
		for i in m:
			var a := _w(i - 2, m)
			var b := _w(i + 2, m)
			ys.append((pts[a].y + pts[i].y * 2.0 + pts[b].y) * 0.25)
			hs.append((half_w[a] + half_w[i] * 2.0 + half_w[b]) * 0.25)
		for i in m:
			pts[i].y = ys[i]
			half_w[i] = maxf(hs[i], 3.2)
	tans.resize(m)
	rights.resize(m)
	dists.resize(m)
	curv.resize(m)
	usable_l.resize(m)
	usable_r.resize(m)
	for i in m:
		var a := pts[_w(i - 2, m)]
		var b := pts[_w(i + 2, m)]
		var t := (b - a).normalized()
		tans[i] = t
		rights[i] = Vector3(-t.z, 0.0, t.x).normalized()
		if i > 0:
			acc += pts[i].distance_to(pts[i - 1])
		dists[i] = acc
		usable_l[i] = half_w[i]
		usable_r[i] = half_w[i]
		_grid.get_or_add(_cell(pts[i]), []).append(i)
	for i in m:
		var t0 := tans[_w(i - 4, m)]
		var t1 := tans[_w(i + 4, m)]
		var ang := Vector2(t0.x, t0.z).angle_to(Vector2(t1.x, t1.z))
		curv[i] = ang / (8.0 * STEP)
	# Tight corners and roundabouts: the real junction is wider than the road ribbon, and
	# the walls follow the smoothed line, so give the cars room there.
	var extra := PackedFloat32Array()
	extra.resize(m)
	for i in m:
		var e := 0.0
		for k in range(-6, 7):
			e = maxf(e, clampf(absf(curv[_w(i + k, m)]) * 70.0, 0.0, 4.5))
		extra[i] = e
	road_hw = PackedFloat32Array(half_w)
	zones.resize(m)
	for i in m:
		zones[i] = "highway" if streets[i] in STATALE else ("street" if road_hw[i] <= 3.4 else "avenue")
	for i in m:
		half_w[i] += extra[i]
		var rr := 1.0 / maxf(absf(curv[i]), 0.0001)
		usable_l[i] = minf(half_w[i], maxf(rr * 0.75, 3.0))
		usable_r[i] = usable_l[i]
	length = acc + (pts[m - 1].distance_to(pts[0]) if closed else 0.0)


## Index clamp (point to point) or wrap (circuit).
func _w(i: int, m: int) -> int:
	return posmod(i, m) if closed else clampi(i, 0, m - 1)


func _compute_racing_line() -> void:
	var m := pts.size()
	var off := PackedFloat32Array()
	off.resize(m)
	for _it in 160:
		for i in (range(m) if closed else range(3, m - 3)):
			var ia := _w(i - 3, m)
			var ib := _w(i + 3, m)
			var a: Vector3 = pts[ia] + rights[ia] * off[ia]
			var b: Vector3 = pts[ib] + rights[ib] * off[ib]
			var target := ((a + b) * 0.5 - pts[i]).dot(rights[i])
			off[i] = clampf(lerpf(off[i], target, 0.5), -(usable_l[i] - 1.8), usable_r[i] - 1.8)
	racing_line.resize(m)
	line_speed.resize(m)
	for i in m:
		racing_line[i] = pts[i] + rights[i] * off[i]
	for i in m:
		var a: Vector3 = racing_line[_w(i - 4, m)]
		var b: Vector3 = racing_line[i]
		var c: Vector3 = racing_line[_w(i + 4, m)]
		var ab := b - a
		var bc := c - b
		var ang := absf(Vector2(ab.x, ab.z).angle_to(Vector2(bc.x, bc.z)))
		var seg := (ab.length() + bc.length()) * 0.5
		line_speed[i] = minf(sqrt(float(layout.ai_lat_acc) * seg / maxf(ang, 0.0001)), 88.0)
	for k in range((m * 2 if closed else m) - 2, -1, -1):
		var i := k % m
		var nx := _w(i + 1, m)
		if not closed and i == m - 1:
			continue
		line_speed[i] = minf(line_speed[i], sqrt(line_speed[nx] * line_speed[nx] + 2.0 * 10.0 * STEP))


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 24.0), floori(p.z / 24.0))


func nearest_sample(p: Vector3, hint := -1, window := 60) -> int:
	var best := -1
	var bd := INF
	var m := pts.size()
	if hint >= 0:
		# Forward-biased: a loop (roundabout) brings the exit close to the entry; looking far
		# back would snap a car at the exit to the entry and make it drive in circles.
		for k in range(-mini(window, 8), window + 1):
			var i := hint + k
			if closed:
				i = posmod(i, m)
			elif i < 0 or i >= m:
				continue
			var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared() + absf(pts[i].y - p.y) * 4.0
			if d < bd:
				bd = d
				best = i
		return best
	var c := _cell(p)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for i: int in _grid.get(c + Vector2i(dx, dz), []):
				var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
				if d < bd:
					bd = d
					best = i
	if best < 0:
		for i in m:
			var d := pts[i].distance_squared_to(p)
			if d < bd:
				bd = d
				best = i
	return best


## True when p (x, z) lies on the race course (grid cells only: cheap, false far away).
func in_course(p: Vector2) -> bool:
	var c := _cell(Vector3(p.x, 0.0, p.y))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for i: int in _grid.get(c + Vector2i(dx, dz), []):
				if Vector2(pts[i].x, pts[i].z).distance_to(p) < half_w[i] + 0.5:
					return true
	return false


func start_transform(slot: int) -> Transform3D:
	var i0 := int(float(layout.start_offset) / STEP)
	var i := _w(i0 - slot / 2 * 5 - (4 if closed else 0), pts.size())
	var side := -1.0 if slot % 2 == 0 else 1.0
	var p := pts[i] + rights[i] * side * half_w[i] * 0.4 + Vector3.UP * 0.5
	p.y = maxf(p.y, world.height_at(p.x, p.z) + 0.5) if world else p.y
	return Transform3D(Basis.looking_at(tans[i], Vector3.UP), p)


func finish_index() -> int:
	if route.has("finish_m"):
		return int(float(route.finish_m) / STEP)
	return pts.size() - 1 - int(12.0 / STEP)


func street_at(i: int) -> String:
	return streets[clampi(i, 0, streets.size() - 1)] if streets.size() > 0 else ""


func signal_state(_j: int) -> int:
	return 0


func signal_time_left(_j: int) -> float:
	return 99.0


func district_at(i: int) -> String:
	return street_at(i)


# --------------------------------------------------------------------------------------
# Fences
# --------------------------------------------------------------------------------------

## Wall distance from the centre line: road + pad, but never past 80% of the bend radius
## (a bigger offset would fold the inner wall across the road in a tight roundabout).
func wall_off(i: int) -> float:
	var r := 1.0 / maxf(absf(_curv_s[i]), 0.0001)
	return minf(half_w[i] + WALL_PAD, maxf(r * 0.8, 3.5))


func _build_walls() -> void:
	# Curvature smoothed over a wider window for the wall offsets.
	var m0 := pts.size()
	_curv_s.resize(m0)
	for i in m0:
		var c := 0.0
		for k in range(-3, 4):
			c = maxf(c, absf(curv[_w(i + k, m0)]))
		_curv_s[i] = c
	var body := StaticBody3D.new()
	body.name = "CourseWalls"
	add_child(body)
	var m := pts.size()
	var faces := _build_fences()
	# Bridges: a wall at the parapet (falling into the river is no fun).
	for side: float in [-1.0, 1.0]:
		for i in range(0, m if closed else m - 1):
			if not _on_bridge(i):
				continue
			var j := (i + 1) % m
			var a := pts[i] + rights[i] * side * wall_off(i) + Vector3.DOWN * 1.0
			var b := pts[j] + rights[j] * side * wall_off(j) + Vector3.DOWN * 1.0
			var a2 := a + Vector3.UP * (WALL_H + 1.0)
			var b2 := b + Vector3.UP * (WALL_H + 1.0)
			faces.append_array([a, b, b2, a, b2, a2])
	# End caps: behind the grid and past the finish.
	for k: int in ([] if closed else [0, m - 1]):
		var c := pts[k] + (tans[k] * (-6.0 if k == 0 else 25.0))
		var l := c - rights[k] * (half_w[k] + FENCE_GAP_JUNCTION + 4.0) + Vector3.DOWN * 4.0
		var r := c + rights[k] * (half_w[k] + FENCE_GAP_JUNCTION + 4.0) + Vector3.DOWN * 4.0
		faces.append_array([l, r, r + Vector3.UP * 12.0, l, r + Vector3.UP * 12.0, l + Vector3.UP * 12.0])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	# Course floor: a ribbon a few cm over the smoothed route height, so bridge decks, kerbs and
	# tile seams never trip a car (OSM curb / deck / parapet colliders are off, osm_roads.gd).
	var floor_faces := PackedVector3Array()
	for k in range(0, m if closed else m - 1):
		var j := (k + 1) % m
		var wa := wall_off(k)
		var wb := wall_off(j)
		var up := Vector3.UP * 0.05
		var la := pts[k] - rights[k] * wa + up
		var ra := pts[k] + rights[k] * wa + up
		var lb := pts[j] - rights[j] * wb + up
		var rb := pts[j] + rights[j] * wb + up
		floor_faces.append_array([la, ra, rb, la, rb, lb])
	var fshape := ConcavePolygonShape3D.new()
	fshape.backface_collision = true
	fshape.set_faces(floor_faces)
	var fcs := CollisionShape3D.new()
	fcs.shape = fshape
	body.add_child(fcs)


func _on_bridge(i: int) -> bool:
	for k in range(-4, 5):
		var j := _w(i + k, pts.size())
		if _bridge[j] == 1:
			return true
	return false


## Distance from p to the nearest course edge (road edge, any part of the route), up to ~48 m.
func _course_clearance(p: Vector3) -> float:
	var c := _cell(p)
	var best := 1.0e9
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for i: int in _grid.get(c + Vector2i(dx, dz), []):
				best = minf(best, Vector2(pts[i].x - p.x, pts[i].z - p.z).length() - half_w[i])
	return best


## Fence lines both sides: offset FENCE_GAP past the road (more near junctions), dropped where
## the offset point would come close to another stretch of the course (inner side of tight
## bends, loops, the route passing back nearby) or on bridges. Returns collision faces, adds
## the meshes (chunks of FENCE_CHUNK points).
const FENCE_STEP := 2          ## every 2 samples = 4 m
const FENCE_CHUNK := 60

func _build_fences() -> PackedVector3Array:
	var m := pts.size()
	var junction := PackedByteArray()
	junction.resize(m)
	for i in m:
		if absf(_curv_s[i]) > 1.0 / 45.0:
			for k in range(-25, 26):
				junction[_w(i + k, m)] = 1
	var faces := PackedVector3Array()
	var lines: Array = []
	for side: float in [-1.0, 1.0]:
		var line := PackedVector3Array()
		for i in range(0, m, FENCE_STEP):
			var gap := FENCE_GAP_JUNCTION if junction[i] == 1 else FENCE_GAP
			var f := pts[i] + rights[i] * side * (half_w[i] + gap)
			var ok := not _on_bridge(i) and _course_clearance(f) > gap * 0.7
			if ok:
				f.y = world.elev.height(f.x, f.z)
				if not line.is_empty() and line[line.size() - 1].distance_to(f) > 14.0:
					ok = false
			if ok:
				line.append(f)
			if not ok or i + FENCE_STEP >= m:
				if line.size() >= 3:
					lines.append(line)
				line = PackedVector3Array()
				if ok:
					line.append(f)
		if closed and line.size() >= 3:
			lines.append(line)
	for line: PackedVector3Array in lines:
		for k in line.size() - 1:
			var a := line[k] + Vector3.DOWN * 1.5
			var b := line[k + 1] + Vector3.DOWN * 1.5
			var h := Vector3.UP * (FENCE_H + 2.5)
			faces.append_array([a, b, b + h, a, b + h, a + h])
		var k0 := 0
		while k0 < line.size() - 1:
			_fence_mesh(line.slice(k0, mini(k0 + FENCE_CHUNK + 1, line.size())))
			k0 += FENCE_CHUNK
	return faces


var _fence_mat: StandardMaterial3D
var _post_mat: StandardMaterial3D

## Orange site-fence mesh panels (two-sided, slightly glowing at night) + white posts.
func _fence_mesh(line: PackedVector3Array) -> void:
	if _fence_mat == null:
		_fence_mat = StandardMaterial3D.new()
		_fence_mat.albedo_color = Color(1.0, 0.42, 0.08, 0.82)
		_fence_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		_fence_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_fence_mat.emission_enabled = true
		_fence_mat.emission = Color(1.0, 0.35, 0.05)
		_fence_mat.emission_energy_multiplier = 0.35
		_fence_mat.roughness = 0.8
		_post_mat = StandardMaterial3D.new()
		_post_mat.albedo_color = Color(0.92, 0.92, 0.9)
		_post_mat.roughness = 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var n := Vector3(b.z - a.z, 0.0, a.x - b.x).normalized()
		for band: Vector2 in [Vector2(0.15, 0.95), Vector2(1.08, FENCE_H)]:
			var a0 := a + Vector3.UP * band.x
			var b0 := b + Vector3.UP * band.x
			var a1 := a + Vector3.UP * band.y
			var b1 := b + Vector3.UP * band.y
			st.set_normal(n)
			for v in [a0, b0, b1, a0, b1, a1]:
				st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _fence_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 700.0
	add_child(mi)
	var post := BoxMesh.new()
	post.size = Vector3(0.09, FENCE_H + 0.1, 0.09)
	post.material = _post_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = post
	mm.instance_count = line.size()
	for k in line.size():
		mm.set_instance_transform(k, Transform3D(Basis(), line[k] + Vector3.UP * (FENCE_H * 0.5)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 450.0
	add_child(mmi)


## "road" on the tarmac (the course ribbon or any drivable OSM road), else "off".
func surface_at(p: Vector3, hint := -1) -> String:
	var i := nearest_sample(p, hint, 40)
	if i >= 0:
		var d := Vector2(p.x - pts[i].x, p.z - pts[i].z)
		if absf(d.dot(Vector2(rights[i].x, rights[i].z))) < half_w[i] + 1.2 and d.length() < half_w[i] + 6.0:
			return "road"
	if world and world.road_clearance(p.x, p.z, false) < 0.6:
		return "road"
	return "off"


# --------------------------------------------------------------------------------------
# Streaming
# --------------------------------------------------------------------------------------

func _keys_for(p: Vector3, ahead: float, from_i: int) -> Array[String]:
	var out: Array[String] = []
	var seen := {}
	for k in OsmTiles.keys_near(Vector2(p.x, p.z), NEAR):
		var s := OsmTiles.key_str(k)
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	var n := int(ahead / STEP)
	for k2 in range(0, n, 20):
		var i := from_i + k2
		if closed:
			i = posmod(i, pts.size())
		elif i >= pts.size():
			break
		for k in OsmTiles.keys_near(Vector2(pts[i].x, pts[i].z), 260.0):
			var s := OsmTiles.key_str(k)
			if not seen.has(s):
				seen[s] = true
				out.append(s)
	# nearest first
	out.sort_custom(func(a: String, b: String) -> bool:
		return OsmTiles.rect_dist(OsmTiles.rect_of(OsmTiles.parse_key(a)), Vector2(p.x, p.z)) \
			< OsmTiles.rect_dist(OsmTiles.rect_of(OsmTiles.parse_key(b)), Vector2(p.x, p.z)))
	return out


func _load_tile(key: String) -> Variant:
	var path := TILES % key
	if not FileAccess.file_exists(path):
		return null
	var b := FileAccess.get_file_as_bytes(path).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	return JSON.parse_string(b.get_string_from_utf8())


func _process(delta: float) -> void:
	_t += delta
	if world == null or pts.is_empty() or watch.is_empty():
		return
	if int(_t * 2.0) == int((_t - delta) * 2.0):
		return
	# The player's view matters: build around it and along the route ahead of it (the leader
	# among the rivals too, on a sprint, so nobody drives into the void).
	var p0: Node3D = watch[0]
	if not is_instance_valid(p0):
		return
	var anchor := p0.global_position
	var pi := nearest_sample(anchor)
	var lead := pi
	if not closed:
		for c: Node3D in watch:
			if is_instance_valid(c):
				lead = maxi(lead, nearest_sample(c.global_position))
	var wanted := {}
	for k in _keys_for(anchor, AHEAD, pi):
		wanted[k] = true
	if lead > pi:   # the leader on a sprint: the town around it, so it never drives into the void
		for k in OsmTiles.keys_near(Vector2(pts[lead].x, pts[lead].z), 300.0):
			wanted[OsmTiles.key_str(k)] = true
	for k: String in wanted:
		if not _want.has(k) and FileAccess.file_exists(TILES % k):
			_want[k] = true
			_queue.append(k)
	# Drop built tiles nobody wants any more (never the one being built).
	for key: Vector2i in world.tiles.keys():
		var ks := OsmTiles.key_str(key)
		if wanted.has(ks) or ks == _building or _queue.has(ks):
			continue
		var r := OsmTiles.rect_of(key)
		var far := true
		for c: Node3D in watch:
			if is_instance_valid(c) and OsmTiles.rect_dist(r, Vector2(c.global_position.x, c.global_position.z)) < DROP:
				far = false
				break
		if far:
			world.remove_tile(key)
			_want.erase(ks)
			if _log:
				print("[stream] -%s" % ks)
	# Queued tiles that are no longer wanted: skip them.
	_queue = _queue.filter(func(k: String) -> bool:
		if wanted.has(k):
			return true
		_want.erase(k)
		return false)
	if not _streaming and not _queue.is_empty():
		_stream()


func _ahead_of_anyone(r: Rect2, lead: int) -> bool:
	for k2 in range(0, int(AHEAD / STEP), 20):
		var i := lead + k2
		if closed:
			i = posmod(i, pts.size())
		elif i >= pts.size():
			break
		if OsmTiles.rect_dist(r, Vector2(pts[i].x, pts[i].z)) < 260.0:
			return true
	return false


func _stream() -> void:
	_streaming = true
	while not _queue.is_empty() and is_inside_tree():
		var k: String = _queue.pop_front()
		_building = k
		var d: Variant = _load_tile(k)
		if d is Dictionary:
			var t0 := Time.get_ticks_msec()
			await world.add_tile(d)
			if _log:
				print("[stream] +%s %d ms, queue %d, built %d" % [k, Time.get_ticks_msec() - t0, _queue.size(), world.tiles.size()])
	_building = ""
	_streaming = false
