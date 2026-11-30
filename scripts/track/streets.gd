extends RefCounted
## Street network around the race road: signalised junctions with side roads, the opposite
## carriageways (avenue one-way pair beyond the median, parallel expressway deck), and the
## street furniture that hangs off them. plan() runs before the road / city are built
## (reserves space, opens the kerbs), build() after them.

const STEP := 2.0
const OPP_AVE_W := 10.6        ## avenue opposite carriageway (3 lanes)
const OPP_AVE_WALK := 5.0      ## its far sidewalk
const OPP_HWY_GAP := 3.6       ## gap between the race deck and the parallel deck
const OPP_HWY_W := 12.0        ## parallel deck carriageway (2 lanes + shoulders)
const CORNER_R := 3.5          ## kerb return radius at junction corners
const SIDE_WALK := 3.0         ## side-road sidewalks
const SIDE_LEN := 92.0         ## visible length of a side road
const SIDE_STOP := 30.0        ## side roads are blocked (waiting cars + wall) this far in

var b                          ## track builder (untyped: dynamic calls)
var m := 0


# ======================================================================================
# plan
# ======================================================================================

func plan(builder: Node3D) -> void:
	b = builder
	m = b.pts.size()
	b.opp_r.resize(m)
	b.opp_r.fill(0.0)
	bag = MeshBag.new()
	paint = MeshBag.new()
	_mats()
	_plan_opposite()
	_plan_junctions()
	_plan_ped_bridges()


## Contiguous runs [start, count] of a zone (handles the wrap at index 0).
func runs(zone: String) -> Array:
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


## Indices of the straight middle of a run (tangent within ~10 deg of the middle tangent).
func _straight(run: Array, min_n: int, dot_min := 0.985) -> Array[int]:
	var idx: Array[int] = []
	for j in int(run[1]):
		idx.append((int(run[0]) + j) % m)
	if idx.size() < min_n:
		return []
	var mid: Vector3 = b.tans[idx[idx.size() / 2]]
	while idx.size() > min_n and (b.tans[idx[0]] as Vector3).dot(mid) < dot_min:
		idx.pop_front()
	while idx.size() > min_n and (b.tans[idx[-1]] as Vector3).dot(mid) < dot_min:
		idx.pop_back()
	return idx


func _plan_opposite() -> void:
	if b.layout.get("venue", "") == "drift":
		return
	var start_i := int(float(b.layout.get("start_offset", 40.0)) / STEP)
	# Avenue: divided boulevard. Japan drives on the left, so the opposite carriageway is on
	# the race road's RIGHT: the right sidewalk becomes the planted median, beyond its wall
	# line run the oncoming lanes and their far sidewalk. Both ends turn away from the race
	# road into side streets.
	for run in runs("avenue"):
		var idx := _straight(run, 60)
		# longest stretch clear of the start gantry and of right-hand openings (shortcut)
		var best: Array[int] = []
		var cur: Array[int] = []
		for i in idx:
			var bad: bool = absi(posmod(i - start_i + m / 2, m) - m / 2) < 30 or b.near_open(i, 30)
			if bad:
				if cur.size() > best.size():
					best = cur
				cur = []
			else:
				cur.append(i)
		if cur.size() > best.size():
			best = cur
		if best.size() < 70:
			continue
		best = best.slice(4, best.size() - 4)
		var line := PackedVector3Array()
		for i in best:
			var off: float = b.half_w[i] + b.sidewalk(i) + OPP_AVE_W * 0.5
			line.append(b.pts[i] + b.rights[i] * off)
			b.opp_r[i] = OPP_AVE_W
		var i0: int = best[0]
		var i1: int = best[-1]
		var head := _arc_away(line[0], -b.tans[i0], b.rights[i0], 18.0, 130.0)
		head.reverse()
		var tail := _arc_away(line[-1], b.tans[i1], b.rights[i1], 18.0, 130.0)
		var full := head
		full.append_array(line)
		full.append_array(tail)
		full.reverse()
		b.opposite.append({"pts": full, "width": OPP_AVE_W, "lanes": 3, "elevated": false, "zone": "avenue",
			"i0": i0, "i1": i1})
		_keep_path(full, OPP_AVE_W * 0.5 + OPP_AVE_WALK + 1.0)
	# Expressway: a parallel deck on the right (infield) wherever the race deck is up.
	for run in runs("highway"):
		var idx: Array[int] = []
		for j in int(run[1]):
			var i: int = (int(run[0]) + j) % m
			if float(b.pts[i].y) > 5.0:
				idx.append(i)
		if idx.size() < 40:
			continue
		var line := PackedVector3Array()
		for i in idx:
			var off: float = b.half_w[i] + b.sidewalk(i) + OPP_HWY_GAP + OPP_HWY_W * 0.5
			line.append(b.pts[i] + b.rights[i] * off)
		# smooth the offset curve (inside of bends)
		for _it in 6:
			for k in range(1, line.size() - 1):
				line[k] = (line[k - 1] + line[k] * 2.0 + line[k + 1]) * 0.25
		# ends: curve away into the infield (right) and run on, never back over the race road
		var i0: int = idx[0]
		var i1: int = idx[-1]
		var head := _arc_away(line[0], -b.tans[i0], b.rights[i0], 45.0, 160.0)
		var tail := _arc_away(line[-1], b.tans[i1], b.rights[i1], 45.0, 160.0)
		head = _trim_conflicts(head, OPP_HWY_W * 0.5 + 1.0)
		tail = _trim_conflicts(tail, OPP_HWY_W * 0.5 + 1.0)
		head.reverse()
		var full := head
		full.append_array(line)
		full.append_array(tail)
		line = full
		line.reverse()
		b.opposite.append({"pts": line, "width": OPP_HWY_W, "lanes": 2, "elevated": true, "zone": "highway",
			"i0": idx[0], "i1": idx[-1]})
		_keep_path(line, OPP_HWY_W * 0.5 + 3.0)


## Continue a carriageway from p heading `dir`, turning 90 deg toward `out` (radius R), then
## straight on for `straight` metres. Returns the new points (excluding p).
func _arc_away(p: Vector3, dir: Vector3, out: Vector3, R: float, straight: float) -> PackedVector3Array:
	var res := PackedVector3Array()
	dir.y = 0.0
	out.y = 0.0
	dir = dir.normalized()
	out = out.normalized()
	var c := p + out * R
	var n := int(R * PI * 0.5 / STEP) + 1
	for a in range(1, n + 1):
		var th := float(a) / n * PI * 0.5
		res.append(c - out * R * cos(th) + dir * R * sin(th))
	var last := res[-1]
	for k in range(1, int(straight / STEP) + 1):
		res.append(last + out * (k * STEP))
	return res


## Cut a continuation at its first point that comes within `margin` of the race road's
## edge at a similar height (|dy| < 7 m).
func _trim_conflicts(ext: PackedVector3Array, margin: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in ext:
		if _road_conflict(p, margin):
			break
		out.append(p)
	return out


func _road_conflict(p: Vector3, margin: float) -> bool:
	var c := Vector2i(floori(p.x / 24.0), floori(p.z / 24.0))
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			for i in b._grid.get(c + Vector2i(dx, dz), []):
				if absf(float(b.pts[i].y) - p.y) > 7.0:
					continue
				var d := Vector2(b.pts[i].x - p.x, b.pts[i].z - p.z).length()
				if d < float(b.half_w[i]) + b.sidewalk(i) + margin:
					return true
	return false


func _extend(line: PackedVector3Array, ext: float) -> PackedVector3Array:
	if line.size() < 4:
		return line
	var t0 := (line[0] - line[3]).normalized()
	var t1 := (line[-1] - line[-4]).normalized()
	t0.y = 0.0
	t1.y = 0.0
	t0 = t0.normalized()
	t1 = t1.normalized()
	var out := PackedVector3Array()
	var steps := int(ext / STEP)
	for k in range(steps, 0, -1):
		out.append(line[0] + t0 * (k * STEP))
	out.append_array(line)
	for k in range(1, steps + 1):
		out.append(line[-1] + t1 * (k * STEP))
	return out


func _keep_path(line: PackedVector3Array, half: float) -> void:
	for k in range(0, line.size(), 3):
		var p := line[k]
		b.keepouts.append(Rect2(p.x - half, p.z - half, half * 2.0, half * 2.0))


func _plan_junctions() -> void:
	if b.layout.get("venue", "") == "drift":
		return
	var start_i := int(float(b.layout.get("start_offset", 40.0)) / STEP)
	var spacing := {"street": 55, "avenue": 88, "harbor": 110}
	var widths := {"street": 7.0, "avenue": 9.0, "harbor": 9.5}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(b.track_id) + 77
	for zone in ["street", "avenue", "harbor"]:
		for run in runs(zone):
			var n: int = run[1]
			var j := 34
			while j < n - 34:
				var i: int = (int(run[0]) + j) % m
				if not _junction_ok(i, start_i, zone):
					j += 6
					continue
				var w: float = widths[zone]
				var sides: Array = []
				match zone:
					"street":
						sides = [-1.0, 1.0] if rng.randf() < 0.55 else [[-1.0], [1.0]][rng.randi() % 2]
					"avenue":
						sides = [-1.0]          # under the rail viaduct; the right side is the median
						if float(b.opp_r[i]) <= 0.0 and rng.randf() < 0.5:
							sides = [-1.0, 1.0]
						if b.station_i >= 0 and absi(posmod(i - b.station_i + m / 2, m) - m / 2) < 40:
							j += 6
							continue
					"harbor":
						sides = [1.0]
				var mouth := w * 0.5 + maxf(CORNER_R, b.sidewalk(i))
				var i_stop := (i - int((mouth + 4.6 + 1.2) / STEP) + m) % m
				b.junctions.append({"i": i, "sides": sides, "width": w, "mouth": mouth, "zone": zone,
					"i_stop": i_stop, "s_stop": float(b.dists[i_stop]), "phase": 0.0})
				j += int(spacing[zone])
	# Sort in race order and give the signals a green wave (~14 m/s) with some jitter.
	b.junctions.sort_custom(func(a, c) -> bool: return int(a["i"]) < int(c["i"]))
	for k in b.junctions.size():
		var jn: Dictionary = b.junctions[k]
		jn["phase"] = fposmod(-float(b.dists[jn["i"]]) / 14.0 + rng.randf_range(-3.0, 3.0), b.SIGNAL_CYCLE)
	# Per-sample junction zones for the road paint: 0.5 approach (solid yellow lane lines,
	# no lane changes), 1 inside the junction (no lane paint).
	b.jn_zone.resize(m)
	b.jn_zone.fill(0.0)
	for jn in b.junctions:
		var i_stop: int = jn["i_stop"]
		for k in range(-16, 1):
			b.jn_zone[(i_stop + k + m) % m] = maxf(b.jn_zone[(i_stop + k + m) % m], 0.5)
		var far := int(ceil((float(jn["mouth"]) + 5.8) / STEP))
		for k in range(1, (int(jn["i"]) - i_stop + m) % m + far + 1):
			b.jn_zone[(i_stop + k) % m] = 1.0
	# Open the kerb / wall across each mouth.
	for jn in b.junctions:
		var half := int(ceil(float(jn["mouth"]) / STEP))
		for k in range(-half, half + 1):
			var i := (int(jn["i"]) + k + m) % m
			for s in jn["sides"]:
				b.mark_mouth(i, float(s))
		# keep the city off the side-road corridor
		for s in jn["sides"]:
			var r: Vector3 = b.rights[jn["i"]] * float(s)
			var base: Vector3 = b.pts[jn["i"]] + r * (b.half_w[jn["i"]] + b.sidewalk(jn["i"]))
			var hw: float = float(jn["width"]) * 0.5 + SIDE_WALK + 0.2
			for d in range(0, int(SIDE_LEN), 6):
				var p: Vector3 = base + r * float(d)
				b.keepouts.append(Rect2(p.x - hw, p.z - hw, hw * 2.0, hw * 2.0))


func _junction_ok(i: int, start_i: int, zone: String) -> bool:
	var win := 10 if zone == "street" else 16
	for k in range(-win, win + 1):
		var q := (i + k + m) % m
		if b.zones[q] != zone or absf(float(b.curv[q])) > (1.0 / 70.0 if zone == "street" else 1.0 / 160.0) or float(b.pts[q].y) > 0.6:
			return false
	if absi(posmod(i - start_i + m / 2, m) - m / 2) < 45:
		return false
	if b.near_open(i, 22) or b.near_closure(i):
		return false
	for jn in b.junctions:
		if absi(posmod(int(jn["i"]) - i + m / 2, m) - m / 2) < 36:
			return false
	return true


func _plan_ped_bridges() -> void:
	b.ped_bridges.clear()
	if b.layout.get("venue", "") == "drift":
		return
	var start_i := int(float(b.layout.get("start_offset", 40.0)) / STEP)
	for run in runs("street"):
		var n: int = run[1]
		var made := 0
		for j in range(40, n - 40, 7):
			if made >= 2:
				break
			var i: int = (int(run[0]) + j) % m
			if float(b.half_w[i]) + b.sidewalk(i) > 10.2 or absi(posmod(i - start_i + m / 2, m) - m / 2) < 40:
				continue
			var ok := true
			for k in range(-7, 8):
				var q := (i + k + m) % m
				if b.zones[q] != "street" or absf(float(b.curv[q])) > 1.0 / 60.0 or b.edge_open(q, 1.0) or b.edge_open(q, -1.0):
					ok = false
					break
			for jn in b.junctions:
				if absi(posmod(int(jn["i"]) - i + m / 2, m) - m / 2) < 20:
					ok = false
			for pb in b.ped_bridges:
				if absi(posmod(int(pb) - i + m / 2, m) - m / 2) < 120:
					ok = false
			if not ok:
				continue
			b.ped_bridges.append(i)
			made += 1
			# stairs + columns sit beyond the sidewalks: keep the buildings off them
			for s: float in [-1.0, 1.0]:
				var c: Vector3 = b.pts[i] + b.rights[i] * s * 12.4
				b.keepouts.append(Rect2(c.x - 14.5, c.z - 14.5, 29.0, 29.0))


# ======================================================================================
# build
# ======================================================================================

const Kit := preload("res://scripts/track/kit.gd")
const MeshBag := preload("res://scripts/track/mesh_bag.gd")
const SIDEWALK := preload("res://shaders/sidewalk.gdshader")
const PAINT := preload("res://shaders/road_paint.gdshader")
const MANHOLE := preload("res://shaders/manhole.gdshader")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const LATIN_FONT := preload("res://assets/fonts/RussoOne-Regular.ttf")
const WHITE := Color(0.92, 0.92, 0.9)
const YELLOW := Color(0.95, 0.65, 0.1)

var root: Node3D
var bag: MeshBag
var paint: MeshBag
var col := PackedVector3Array()
var walk_mat: ShaderMaterial
var paint_mat: ShaderMaterial
var wire_mat: StandardMaterial3D
var rng: RandomNumberGenerator
var _signals: Array = []          ## per junction: {state, main: {g,y,r}, ped: {r,g}, side: {g,y,r}}
var _lamp_spots: Array = []       ## world positions of lamps / poles on sidewalks (spacing checks)
var _wires: PackedVector3Array = PackedVector3Array()


func _mats() -> void:
	walk_mat = ShaderMaterial.new()
	walk_mat.shader = SIDEWALK
	paint_mat = ShaderMaterial.new()
	paint_mat.shader = PAINT
	wire_mat = StandardMaterial3D.new()
	wire_mat.albedo_color = Color(0.02, 0.02, 0.022)
	wire_mat.roughness = 0.35
	wire_mat.metallic = 0.4
	wire_mat.cull_mode = BaseMaterial3D.CULL_DISABLED


func sidewalk_mat() -> ShaderMaterial:
	if walk_mat == null:
		_mats()
	return walk_mat


func build(builder: Node3D) -> void:
	b = builder
	m = b.pts.size()
	rng = b.rng()
	if walk_mat == null:
		_mats()
	root = Node3D.new()
	root.name = "Streets"
	b.add_child(root)
	for k in b.junctions.size():
		var jn: Dictionary = b.junctions[k]
		for s in jn["sides"]:
			_side_road(jn, float(s))
		_main_marks(jn)
		_signals.append(_junction_signals(jn))
		bag.flush(root, "junction", false, 500.0)
		paint.flush(root, "junction_paint", false, 260.0)
	for op in b.opposite:
		_opposite_road(op)
	bag.flush(root, "opposite", false, 900.0)
	paint.flush(root, "opposite_paint", false, 300.0)
	_avenue_aprons()
	_lamps()
	_poles_and_wires()
	_trees()
	_bus_stops()
	_guard_pipes()
	_expressway_walls()
	_median_fence()
	for i in b.ped_bridges:
		_ped_bridge(int(i))
	bag.flush(root, "street_misc", false, 500.0)
	paint.flush(root, "street_paint", false, 260.0)
	_flush_wires()
	b.collide(col)
	col = PackedVector3Array()


## Called every frame by the track: drives the signal lamps.
func update(_delta: float) -> void:
	for k in _signals.size():
		var sg: Dictionary = _signals[k]
		var st: int = b.signal_state(k)
		if st == int(sg["state"]):
			continue
		sg["state"] = st
		_lamp(sg["main"], st)
		# side roads: green only while the main road is red (after an all-red second)
		var side_st := 2
		var c := fposmod(b._t + float(b.junctions[k]["phase"]), b.SIGNAL_CYCLE)
		if st == 2:
			side_st = 0 if c > 23.0 and c < b.SIGNAL_CYCLE - 4.0 else (1 if c >= b.SIGNAL_CYCLE - 4.0 else 2)
		_lamp(sg["side"], side_st)
		var ped: Dictionary = sg["ped"]
		(ped["g"] as StandardMaterial3D).emission_energy_multiplier = 5.0 if st == 2 else 0.0
		(ped["r"] as StandardMaterial3D).emission_energy_multiplier = 0.0 if st == 2 else 5.0
	# side aspects also change while the main road stays red
	for k in _signals.size():
		var sg: Dictionary = _signals[k]
		if int(sg["state"]) != 2:
			continue
		var c := fposmod(b._t + float(b.junctions[k]["phase"]), b.SIGNAL_CYCLE)
		var side_st := 0 if c > 23.0 and c < b.SIGNAL_CYCLE - 4.0 else (1 if c >= b.SIGNAL_CYCLE - 4.0 else 2)
		if side_st != int(sg.get("side_state", -1)):
			sg["side_state"] = side_st
			_lamp(sg["side"], side_st)


func _lamp(ls: Dictionary, st: int) -> void:
	(ls["g"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if st == 0 else 0.03
	(ls["y"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if st == 1 else 0.03
	(ls["r"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if st == 2 else 0.03


# --------------------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------------------

## Point on the race road at u metres along from sample i and `lat` metres to the right.
func mp(i: int, u: float, lat: float, y := 0.0) -> Vector3:
	var f := float(i) + u / STEP
	var i0 := posmod(int(floor(f)), m)
	var i1 := (i0 + 1) % m
	var t: float = f - floor(f)
	var p: Vector3 = (b.pts[i0] as Vector3).lerp(b.pts[i1], t)
	var r: Vector3 = (b.rights[i0] as Vector3).lerp(b.rights[i1], t).normalized()
	return p + r * lat + Vector3.UP * y


func _quad_col(a: Vector3, bb: Vector3, c: Vector3, d: Vector3) -> void:
	col.append_array([a, bb, c, a, c, d])


## Painted rectangle on the road: centre, along-axis (unit, horizontal), length, width.
func _paint_rect(c: Vector3, along: Vector3, length: float, width: float, colr := WHITE) -> void:
	var a := Vector3(along.x, 0, along.z).normalized()
	var r := a.cross(Vector3.UP)
	var y := Vector3.UP * 0.025
	var h := a * length * 0.5
	var w := r * width * 0.5
	paint.quad_f(paint_mat, Vector3.UP, c - h - w + y, c + h - w + y, c + h + w + y, c - h + w + y,
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], Vector2.ZERO, colr)


func _label(text: String, size: int, colr: Color, jp: bool, xf: Transform3D, vis := 260.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = JP_FONT if jp else LATIN_FONT
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = colr
	l.shaded = false
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_end = vis
	l.transform = xf
	root.add_child(l)
	return l


func _spot_free(p: Vector3, d: float) -> bool:
	for q in _lamp_spots:
		if (q as Vector3).distance_squared_to(p) < d * d:
			return false
	return true


func _prop(id: String, xf: Transform3D, paint_col := Color(-1, 0, 0), custom := Color(0, 0, 0, 0), vis := 300.0, shadow := false, variant := "") -> Dictionary:
	var d: Dictionary = Kit.prop(id, variant, paint_col)
	b.kit_bat.add(id + variant + paint_col.to_html(), d["mesh"], xf, Color.WHITE, custom, clampf(vis * 0.6, 160.0, 420.0), 0, 0.0, vis + clampf(vis * 0.6, 160.0, 420.0) * 0.5, shadow)
	return d


# --------------------------------------------------------------------------------------
# Junctions
# --------------------------------------------------------------------------------------

func _side_road(jn: Dictionary, s: float) -> void:
	var i: int = jn["i"]
	var w: float = jn["width"]
	var hw := w * 0.5
	var t: Vector3 = b.tans[i]
	t.y = 0.0
	t = t.normalized()
	var r: Vector3 = (b.rights[i] as Vector3) * s
	var o: Vector3 = b.pts[i] + r * b.half_w[i]
	var sw: float = b.sidewalk(i)
	var R: float = float(jn["mouth"]) - hw
	var up := Vector3.UP * 0.15
	var P := func(u: float, v: float) -> Vector3:
		return o + t * u + r * v
	var road: Material = b.road_mat()
	var style7 := Color(0.7, 1.0, 0.0, 1.0)
	# side-road carriageway (two-way, centre line), from the main kerb line outward
	var segs := int(SIDE_LEN / STEP)
	for k in segs:
		var v0 := k * STEP
		var v1 := v0 + STEP
		var jz := 0.5 if v0 < sw + 22.0 else 0.0
		var cc := Color(0.6, jz, 0.0, 1.0)
		bag.quad_f(road, Vector3.UP, P.call(-hw, v0), P.call(hw, v0), P.call(hw, v1), P.call(-hw, v1),
			[Vector2(-hw * s, v0), Vector2(hw * s, v0), Vector2(hw * s, v1), Vector2(-hw * s, v1)], Vector2(hw, 1.0), cc)
		_quad_col(P.call(-hw, v0), P.call(hw, v0), P.call(hw, v1), P.call(-hw, v1))
	# corner fillets (plain asphalt) + raised corner sidewalks with kerb returns
	var n_arc := 7
	for e: float in [-1.0, 1.0]:
		var arc: Array[Vector3] = []
		for a in n_arc + 1:
			var th := float(a) / n_arc * PI * 0.5
			# centre (e*(hw+R), R); from (e*(hw+R), 0) to (e*hw, R)
			arc.append(P.call(e * (hw + R) - e * R * sin(th), R - R * cos(th)))
		var F: Vector3 = P.call(e * hw, 0.0)
		for a in n_arc:
			bag.tri_f(road, Vector3.UP, F, arc[a], arc[a + 1], [Vector2(50, 0), Vector2(50, 1), Vector2(51, 1)], Vector2(50.0, 0.0), style7)
			col.append_array([F, arc[a], arc[a + 1]])
		# kerb face along the arc + corner sidewalk top (fan from the outer corner K)
		var K: Vector3 = P.call(e * (hw + SIDE_WALK), sw)
		var A2: Vector3 = P.call(e * (hw + R), sw)
		var B2: Vector3 = P.call(e * (hw + SIDE_WALK), R)
		var ring: Array[Vector3] = [A2]
		ring.append_array(arc)
		ring.append(B2)
		for a in ring.size() - 1:
			var p0: Vector3 = ring[a] + up
			var p1: Vector3 = ring[a + 1] + up
			bag.tri_f(walk_mat, Vector3.UP, K + up, p0, p1, [_wuv(K, o, t, r), _wuv(ring[a], o, t, r), _wuv(ring[a + 1], o, t, r)], Vector2(0.0, 0.0))
			col.append_array([K + up, p0, p1])
		for a in n_arc:
			var q0: Vector3 = arc[a]
			var q1: Vector3 = arc[a + 1]
			var face: Vector3 = ((q0 + q1) * 0.5 - P.call(e * (hw + R), R)).normalized()
			bag.quad_f(walk_mat, -face, q0, q1, q1 + up, q0 + up, [Vector2(0, a * 0.8), Vector2(0, (a + 1) * 0.8), Vector2(0.15, (a + 1) * 0.8), Vector2(0.15, a * 0.8)], Vector2(3.0, 0.0))
			_quad_col(q0, q1, q1 + up, q0 + up)
		# main sidewalk patch between the arc start and the first regular sidewalk sample
		var u_end := float(int(ceil(float(jn["mouth"]) / STEP)) * STEP + (STEP if e > 0.0 else 0.0))
		var ua := e * (hw + R)
		var ub := e * u_end
		if absf(ub) > absf(ua) + 0.05:
			var a0: Vector3 = mp(i, ua, b.half_w[i] * s) + up
			var a1: Vector3 = mp(i, ub, b.half_w[i] * s) + up
			var c0: Vector3 = mp(i, ua, (b.half_w[i] + sw) * s) + up
			var c1: Vector3 = mp(i, ub, (b.half_w[i] + sw) * s) + up
			bag.quad_f(walk_mat, Vector3.UP, a0, a1, c1, c0, [Vector2(0, ua), Vector2(0, ub), Vector2(sw, ub), Vector2(sw, ua)], Vector2(0.0, 1.3))
			_quad_col(a0, a1, c1, c0)
			bag.quad_f(walk_mat, -r, a0 - up, a1 - up, a1, a0, [Vector2(0, ua), Vector2(0, ub), Vector2(0.15, ub), Vector2(0.15, ua)], Vector2(3.0, 0.0))
			_quad_col(a0 - up, a1 - up, a1, a0)
			# wall from the main wall line to the side-road wall
			var wa: Vector3 = mp(i, ub, (b.half_w[i] + sw) * s)
			var wb: Vector3 = P.call(e * (hw + SIDE_WALK), sw)
			_quad_col(wa, wb, wb + Vector3.UP * 4.0, wa + Vector3.UP * 4.0)
		# side-road sidewalk strip + kerb, and the invisible wall behind it
		var u0 := e * hw
		var u1 := e * (hw + SIDE_WALK)
		var v0 := R
		var v1 := SIDE_LEN
		var s0: Vector3 = P.call(u0, v0) + up
		var s1: Vector3 = P.call(u0, v1) + up
		var s2: Vector3 = P.call(u1, v1) + up
		var s3: Vector3 = P.call(u1, v0) + up
		bag.quad_f(walk_mat, Vector3.UP, s0, s1, s2, s3, [Vector2(0, v0), Vector2(0, v1), Vector2(SIDE_WALK, v1), Vector2(SIDE_WALK, v0)], Vector2(0.0, 1.2))
		_quad_col(s0, s1, s2, s3)
		bag.quad_f(walk_mat, -t * e, s0 - up, s1 - up, s1, s0, [Vector2(0, v0), Vector2(0, v1), Vector2(0.15, v1), Vector2(0.15, v0)], Vector2(3.0, 0.0))
		_quad_col(s0 - up, s1 - up, s1, s0)
		var wl0: Vector3 = P.call(u1, sw)
		var wl1: Vector3 = P.call(u1, SIDE_STOP + 2.0)
		_quad_col(wl0, wl1, wl1 + Vector3.UP * 4.0, wl0 + Vector3.UP * 4.0)
	# crosswalk across the side road + stop line for its traffic, tactile pads at the ends
	var cv0 := sw + 0.8
	var nb := int((w - 0.6) / 0.9)
	for k in nb:
		var u := -hw + 0.5 + k * 0.9 + 0.225
		_paint_rect(P.call(u, cv0 + 2.0), r, 4.0, 0.45)
	var their_left := -s
	_paint_rect(P.call(their_left * hw * 0.5, cv0 + 5.6), t, hw - 0.3, 0.45)
	b.road_text(root, "止まれ", P.call(their_left * hw * 0.5, cv0 + 9.5), -r, 0.8)
	# blocked further in: waiting cars at their stop line, a wall behind them
	var lane_u := their_left * hw * 0.5
	var vq := cv0 + 6.2
	for q in (2 if rng.randf() < 0.6 else 1):
		var kind: String = ["kei", "hatch", "taxi", "minivan", "truck"][rng.randi() % 5]
		var vd: Dictionary = Kit.vehicle(kind, true)
		if vd.get("body") == null:
			continue
		var L: float = vd["len"]
		var cz: float = vd["centre_z"]
		var p: Vector3 = P.call(lane_u, vq + L * 0.5 + cz)
		var paint_c: Color = [Color(0.92, 0.92, 0.9), Color(0.06, 0.06, 0.07), Color(0.5, 0.52, 0.55), Color(0.55, 0.05, 0.06), Color(0.1, 0.18, 0.38)][rng.randi() % 5]
		b.add_parked(kind, Transform3D(Basis.looking_at(r, Vector3.UP), p), paint_c, true)
		vq += L + 1.8
		if vq > SIDE_STOP - 6.0:
			break
	var e0: Vector3 = P.call(-hw - SIDE_WALK, SIDE_STOP)
	var e1: Vector3 = P.call(hw + SIDE_WALK, SIDE_STOP)
	_quad_col(e0, e1, e1 + Vector3.UP * 4.0, e0 + Vector3.UP * 4.0)
	# a few lamps along the side road (one side) and the road continues into the dark
	for d in [16.0, 44.0, 72.0]:
		var e := 1.0 if int(d) % 2 == 0 else -1.0
		var lp: Vector3 = P.call(e * (hw + 0.6), d) + Vector3.UP * 0.15
		var lb := Basis.looking_at(t * e, Vector3.UP)          # +Z (arm) over the side road
		_street_lamp(Transform3D(lb, lp), false, 0.6)


func _wuv(p: Vector3, o: Vector3, t: Vector3, r: Vector3) -> Vector2:
	return Vector2((p - o).dot(r), (p - o).dot(t))


## Main-road paint at a junction: crosswalks both sides, stop line, diamond warnings, arrows.
func _main_marks(jn: Dictionary) -> void:
	var i: int = jn["i"]
	var mouth: float = jn["mouth"]
	var hw: float = b.half_w[i]
	var t: Vector3 = b.tans[i]
	var nb := int((hw * 2.0 - 1.0) / 0.9)
	for e: float in [-1.0, 1.0]:
		var uc := e * (mouth + 3.0)
		for k in nb:
			var lat := -hw + 0.6 + k * 0.9 + 0.225
			var c := mp(i, uc, lat)
			_paint_rect(c, mp(i, uc + 1.0, lat) - c, 4.0, 0.45)
	# stop line before the near crosswalk
	var us := -(mouth + 5.0 + 1.0)
	var l0 := mp(i, us, -hw + 0.4)
	var l1 := mp(i, us, hw - 0.4)
	_paint_rect((l0 + l1) * 0.5, t.cross(Vector3.UP) * -1.0, l0.distance_to(l1), 0.45)
	# diamond warnings (crosswalk ahead) at 30 m and 50 m in every lane
	var lanes := 3.0 if b.zones[i] == "avenue" else (2.0 if b.zones[i] == "harbor" else 1.0)
	var lw: float = (hw - 0.6) / lanes
	for ud: float in [-(mouth + 35.0), -(mouth + 55.0)]:
		for k in int(lanes * 2.0):
			var lat := -(hw - 0.6) + (k + 0.5) * lw
			_diamond(mp(i, ud, lat), mp(i, ud + 1.0, lat) - mp(i, ud, lat))
	# straight-ahead arrows in each lane before the stop line
	for k in int(lanes * 2.0):
		var lat := -(hw - 0.6) + (k + 0.5) * lw
		b.road_text(root, "↑", mp(i, us - 12.0, lat), t, 1.3)


func _diamond(c: Vector3, along: Vector3) -> void:
	var a := Vector3(along.x, 0, along.z).normalized()
	var r := a.cross(Vector3.UP)
	var tip_f := c + a * 2.5
	var tip_b := c - a * 2.5
	var sl := c + r * 0.75
	var sr := c - r * 0.75
	for seg in [[tip_b, sl], [sl, tip_f], [tip_f, sr], [sr, tip_b]]:
		var p0: Vector3 = seg[0]
		var p1: Vector3 = seg[1]
		_paint_rect((p0 + p1) * 0.5, p1 - p0, p0.distance_to(p1) + 0.12, 0.15)


## Japanese signals: race direction on the far-left corner (arm over the lanes), the side
## roads on their near-left corner; pedestrian heads on the main poles.
func _junction_signals(jn: Dictionary) -> Dictionary:
	var sg := {"state": -1, "main": _lamp_set(), "side": _lamp_set(), "ped": {"r": _lamp_mat(Color(1.0, 0.08, 0.05)), "g": _lamp_mat(Color(0.1, 1.0, 0.75))}}
	var i: int = jn["i"]
	var hw: float = b.half_w[i]
	var t: Vector3 = b.tans[i]
	var rr: Vector3 = b.rights[i]
	var mouth: float = jn["mouth"]
	# far-left corner (race direction): +X along the race, +Z (arm) toward the road centre
	var p := mp(i, mouth + 6.5, -(hw + 0.5), 0.15 if float(b.pts[i].y) < 1.0 else 0.0)
	_signal_head(Transform3D(Basis(t, Vector3.UP, rr), p), sg["main"], sg["ped"])
	# a second head on the near-left corner on wide roads
	if hw > 8.5:
		var p2 := mp(i, -(mouth + 6.5), -(hw + 0.5), 0.15)
		if not b.edge_open(posmod(i - int((mouth + 6.5) / STEP), m), -1.0):
			_signal_head(Transform3D(Basis(t, Vector3.UP, rr), p2), sg["main"], sg["ped"])
	for s in jn["sides"]:
		var sd := float(s)
		var r: Vector3 = rr * sd
		var o: Vector3 = b.pts[i] + r * hw
		var their_left := -sd
		var w: float = jn["width"]
		var sp: Vector3 = o + t * (their_left * (w * 0.5 + 0.5)) + r * (b.sidewalk(i) + 7.2) + Vector3.UP * 0.15
		_signal_head(Transform3D(Basis(-r, Vector3.UP, t * sd), sp), sg["side"], {})
	return sg


func _lamp_mat(c: Color) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c * 0.25
	mt.emission_enabled = true
	mt.emission = c
	mt.emission_energy_multiplier = 0.03
	mt.roughness = 0.2
	return mt


func _lamp_set() -> Dictionary:
	return {"g": _lamp_mat(Color(0.1, 1.0, 0.7)), "y": _lamp_mat(Color(1.0, 0.65, 0.05)), "r": _lamp_mat(Color(1.0, 0.07, 0.04))}


func _signal_head(xf: Transform3D, lamps: Dictionary, ped: Dictionary) -> void:
	var src: Mesh = Kit.prop("traffic_signal", "", Color(0.58, 0.6, 0.58))["mesh"]
	if src == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "signal"
	mi.mesh = src
	mi.transform = xf
	mi.visibility_range_end = 320.0
	for k in src.get_surface_count():
		var mt := src.surface_get_material(k)
		var nm := mt.resource_name if mt else ""
		match nm:
			"LampGreen":
				mi.set_surface_override_material(k, lamps["g"])
			"LampYellow":
				mi.set_surface_override_material(k, lamps["y"])
			"LampRed":
				mi.set_surface_override_material(k, lamps["r"])
			"PedRed":
				if ped.has("r"):
					mi.set_surface_override_material(k, ped["r"])
			"PedGreen":
				if ped.has("g"):
					mi.set_surface_override_material(k, ped["g"])
	root.add_child(mi)
	b.add_box_collider(Transform3D(xf.basis, xf.origin + Vector3.UP * 2.0), Vector3(0.3, 4.0, 0.3))
	_lamp_spots.append(xf.origin)


# --------------------------------------------------------------------------------------
# Opposite carriageways
# --------------------------------------------------------------------------------------

func _opposite_road(op: Dictionary) -> void:
	var pts: PackedVector3Array = op["pts"]
	var W: float = op["width"]
	var hw := W * 0.5
	var lanes: float = float(op["lanes"]) * 0.5
	var elevated: bool = op["elevated"]
	var road: Material = b.road_mat()
	var cc := Color(0.3 if elevated else 0.1, 0.0, 1.0 if elevated else 0.0, 1.0)
	var n := pts.size()
	var dist := 0.0
	var conc: Material = b.mat("concrete_dark")
	var conc2: Material = b.mat("concrete")
	var last_pier := -100.0
	for k in n - 1:
		var p0 := pts[k]
		var p1 := pts[k + 1]
		var d0 := _dir(pts, k)
		var d1 := _dir(pts, k + 1)
		var l0 := d0.cross(Vector3.DOWN).normalized()      # left of the oncoming travel (= up x dir)
		var l1 := d1.cross(Vector3.DOWN).normalized()
		var seg := p0.distance_to(p1)
		var a := p0 + l0 * hw
		var c := p0 - l0 * hw
		var a1 := p1 + l1 * hw
		var c1 := p1 - l1 * hw
		bag.quad_f(road, Vector3.UP, c, a, a1, c1, [Vector2(hw, dist), Vector2(-hw, dist), Vector2(-hw, dist + seg), Vector2(hw, dist + seg)], Vector2(hw, lanes), cc)
		if elevated:
			var th := Vector3.DOWN * 1.4
			bag.quad_f(conc, Vector3.DOWN, c + th, a + th, a1 + th, c1 + th, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
			for e: float in [-1.0, 1.0]:
				var q0 := p0 + l0 * e * (hw + 0.6)
				var q1 := p1 + l1 * e * (hw + 0.6)
				var out0 := l0 * e
				bag.quad_f(conc, out0, q0 + th, q1 + th, q1 + Vector3.UP * 1.1, q0 + Vector3.UP * 1.1, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
				bag.quad_f(conc2, -out0, q0 - out0 * 0.6, q1 - out0 * 0.6, q1 + Vector3.UP * 1.1 - out0 * 0.3, q0 + Vector3.UP * 1.1 - out0 * 0.3, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
				bag.quad_f(conc2, Vector3.UP, q0 + Vector3.UP * 1.1 - out0 * 0.3, q1 + Vector3.UP * 1.1 - out0 * 0.3, q1 + Vector3.UP * 1.1, q0 + Vector3.UP * 1.1, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
				if k % 3 == 0:
					b.props.add("reflector_w" if e > 0 else "reflector", Transform3D(Basis.looking_at(d0, Vector3.UP), q0 + Vector3.UP * 0.8 - out0 * 0.5))
			if dist - last_pier > 32.0 and p0.y > 4.0:
				var foot := Vector3(p0.x, 0.0, p0.z)
				if b.clear_of_road(foot, 1.5, 3.0):
					last_pier = dist
					var pb := Basis.looking_at(d0, Vector3.UP)
					bag.box(conc2, Transform3D(pb, foot + Vector3.UP * (p0.y - 1.4) * 0.5), Vector3(2.0, p0.y - 1.4, 2.4))
					bag.box(conc2, Transform3D(pb, foot + Vector3.UP * (p0.y - 2.0)), Vector3(W * 0.8, 1.2, 2.6))
			if k % 20 == 0:
				var lp := p0 + l0 * (hw + 0.45)
				_street_lamp(Transform3D(Basis.looking_at(l0, Vector3.UP), lp), true, 0.0)
		else:
			# kerb + far sidewalk on the oncoming traffic's left
			var up := Vector3.UP * 0.15
			var o0 := a + l0 * OPP_AVE_WALK
			var o1 := a1 + l1 * OPP_AVE_WALK
			bag.quad_f(walk_mat, Vector3.UP, a + up, a1 + up, o1 + up, o0 + up, [Vector2(0, dist), Vector2(0, dist + seg), Vector2(OPP_AVE_WALK, dist + seg), Vector2(OPP_AVE_WALK, dist)], Vector2(1.0, 1.4))
			bag.quad_f(walk_mat, -l0, a, a1, a1 + up, a + up, [Vector2(0, dist), Vector2(0, dist + seg), Vector2(0.15, dist + seg), Vector2(0.15, dist)], Vector2(3.0, 0.0))
			# inner kerb + verge where not alongside the race road's median
			var inner_free: bool = b.clear_of_road(c - l0 * 1.0, 0.3, 3.0)
			if inner_free:
				var i0 := c - l0 * 2.2
				var i1 := c1 - l1 * 2.2
				bag.quad_f(walk_mat, Vector3.UP, c + up, c1 + up, i1 + up, i0 + up, [Vector2(0, dist), Vector2(0, dist + seg), Vector2(2.2, dist + seg), Vector2(2.2, dist)], Vector2(2.0, 2.2))
				bag.quad_f(walk_mat, l0, c, c1, c1 + up, c + up, [Vector2(0, dist), Vector2(0, dist + seg), Vector2(0.15, dist + seg), Vector2(0.15, dist)], Vector2(3.0, 0.0))
			if k % 19 == 7:
				var lp := a + l0 * 0.6 + up
				if _spot_free(lp, 6.0):
					_street_lamp(Transform3D(Basis.looking_at(l0, Vector3.UP), lp), false, 0.6)
		dist += seg
		if k % 120 == 119:
			bag.flush(root, "opposite", false, 900.0)


func _dir(pts: PackedVector3Array, k: int) -> Vector3:
	var a := pts[maxi(k - 1, 0)]
	var c := pts[mini(k + 1, pts.size() - 1)]
	var d := c - a
	d.y = 0.0
	return d.normalized()


## Paved apron between the avenue's left sidewalk and the rail viaduct.
func _avenue_aprons() -> void:
	var ex: float = float(b.setbacks.get("avenue:-1", 0.0))
	if ex <= 0.0:
		return
	for i in m:
		if b.zones[i] != "avenue" or b.edge_open(i, -1.0):
			continue
		var j := (i + 1) % m
		var a0: Vector3 = mp(i, 0.0, -(b.half_w[i] + b.sidewalk(i)), 0.15)
		var a1: Vector3 = mp(j, 0.0, -(b.half_w[j] + b.sidewalk(j)), 0.15)
		var c0: Vector3 = a0 - b.rights[i] * 8.6
		var c1: Vector3 = a1 - b.rights[j] * 8.6
		var dd: float = b.dists[i]
		bag.quad_f(walk_mat, Vector3.UP, a0, a1, c1, c0, [Vector2(0, dd), Vector2(0, dd + STEP), Vector2(8.6, dd + STEP), Vector2(8.6, dd)], Vector2(1.0, 0.0))
		if i % 40 == 39:
			bag.flush(root, "apron", false, 600.0)


# --------------------------------------------------------------------------------------
# Lamps, utility poles + wires, trees, bus stops, guard pipes, expressway walls
# --------------------------------------------------------------------------------------

## Street lamp (GLB) with its light; xf +Z = the arm over the road.
func _street_lamp(xf: Transform3D, sodium: bool, _kerb: float, double := false) -> void:
	var id := "lamp_double" if double else "lamp_single"
	var d := _prop(id, xf, Color(0.16, 0.17, 0.19), Color(0, 0, 0, 0), 520.0, true, "sodium" if sodium else "")
	var names := ["light_F", "light_B"] if double else ["light"]
	for nm in names:
		var lx: Transform3D = xf * Kit.anchor(d, nm)
		var l := SpotLight3D.new()
		l.light_color = Color(1.0, 0.58, 0.25) if sodium else Color(0.9, 0.95, 1.0)
		l.light_energy = 9.0
		l.spot_range = 22.0
		l.spot_angle = 62.0
		l.spot_attenuation = 0.8
		l.light_specular = 0.6
		l.transform = lx
		b.fade(l, 190.0)
		root.add_child(l)
	b.add_box_collider(Transform3D(xf.basis, xf.origin + Vector3.UP * 4.5), Vector3(0.3, 9.0, 0.3))
	_lamp_spots.append(xf.origin)


func _lamps() -> void:
	var spacing := 19
	for i in range(0, m, spacing):
		var z: String = b.zones[i]
		if z == "tunnel" or z == "dock":
			continue
		var side := -1.0 if (i / spacing) % 2 == 0 else 1.0
		if z == "highway":
			side = -1.0
		var avenue_median := z == "avenue" and float(b.opp_r[i]) > 0.0
		if avenue_median and side > 0.0:
			# lamp_double in the middle of the median, one arm over each carriageway
			var mid: Vector3 = mp(i, 0.0, b.half_w[i] + b.sidewalk(i) * 0.5, 0.15)
			var xf := Transform3D(Basis.looking_at(b.rights[i], Vector3.UP), mid)   # +Z (light_F) over the race road
			if _spot_free(xf.origin, 6.0):
				_street_lamp(xf, false, 0.0, true)
			continue
		if b.edge_open(i, side):
			continue
		var r: Vector3 = b.rights[i] * side
		var barrier: bool = z in ["highway", "harbor"]
		var off: float = b.half_w[i] + b.sidewalk(i) + (0.35 if barrier else -0.6)
		var base: Vector3 = b.pts[i] + r * off
		if z != "highway" and float(b.pts[i].y) < 1.0:
			base += Vector3.UP * 0.15
		var xf := Transform3D(Basis.looking_at(r, Vector3.UP), base)     # +Z (arm) toward the road
		if not _spot_free(base, 5.0):
			continue
		_street_lamp(xf, z in ["highway", "harbor"], 0.6)


## Concrete utility poles along Yako-dori and the side roads, wires sagging between them.
func _poles_and_wires() -> void:
	for side: float in [-1.0, 1.0]:
		var prev: Transform3D
		var have_prev := false
		var prev_i := -1000
		var count := 0
		var i := 3 if side < 0 else 17
		while i < m:
			var z: String = b.zones[i]
			if z != "street" or b.edge_open(i, side) or float(b.pts[i].y) > 1.0:
				i += 2
				have_prev = have_prev and i - prev_i < 22
				continue
			var r: Vector3 = b.rights[i] * side
			var base: Vector3 = b.pts[i] + r * (b.half_w[i] + 0.4) + Vector3.UP * 0.15
			if not _spot_free(base, 3.0):
				i += 2
				continue
			var xf := Transform3D(Basis.looking_at(r, Vector3.UP), base)
			var tr := count % 4 == 2
			var id := "utility_pole_transformer" if tr else "utility_pole"
			var d := _prop(id, xf, Color(-1, 0, 0), Color(0, 0, 0, 0), 600.0, true)
			b.add_box_collider(Transform3D(xf.basis, base + Vector3.UP * 6.0), Vector3(0.4, 12.0, 0.4))
			_lamp_spots.append(base)
			if have_prev and i - prev_i < 22:
				_span(prev, xf, d, 1.0)
			# a service drop across the street now and then
			if side < 0.0 and count % 3 == 1:
				var far: Vector3 = b.pts[i] + b.rights[i] * (b.half_w[i] + b.sidewalk(i) + 0.3) + Vector3.UP * 7.4
				_catenary(xf * Kit.anchor(d, "wire_anchor_lv_2").origin, far, 1.0, 0.02)
			prev = xf
			prev_i = i
			have_prev = true
			count += 1
			i += rng.randi_range(14, 17)
	# side roads: one pole line each
	for jn in b.junctions:
		if jn["zone"] != "street":
			continue
		for s in jn["sides"]:
			var i: int = jn["i"]
			var r: Vector3 = b.rights[i] * float(s)
			var t: Vector3 = b.tans[i]
			var o: Vector3 = b.pts[i] + r * b.half_w[i]
			var e := 1.0 if rng.randf() < 0.5 else -1.0
			var prev: Transform3D
			for k in 3:
				var v := 26.0 + k * 28.0
				var base: Vector3 = o + r * v + t * e * (float(jn["width"]) * 0.5 + 0.4) + Vector3.UP * 0.15
				var xf := Transform3D(Basis.looking_at(t * e, Vector3.UP), base)
				var d := _prop("utility_pole", xf, Color(-1, 0, 0), Color(0, 0, 0, 0), 500.0, true)
				if k > 0:
					_span(prev, xf, d, 1.0)
				prev = xf


func _span(a: Transform3D, c: Transform3D, d: Dictionary, _k: float) -> void:
	for nm in ["wire_anchor_hv0_0", "wire_anchor_hv0_1", "wire_anchor_hv0_2", "wire_anchor_hv1_0", "wire_anchor_hv1_2",
			"wire_anchor_lv_0", "wire_anchor_lv_1", "wire_anchor_lv_2", "wire_anchor_tel_0"]:
		var ax: Transform3D = Kit.anchor(d, nm)
		var sag := 0.5 if nm.begins_with("wire_anchor_hv") else 0.8
		_catenary(a * ax.origin, c * ax.origin, sag + rng.randf_range(-0.1, 0.15), 0.016 if nm.ends_with("tel_0") else 0.012)


## Sagging wire between two points (parabolic catenary), as crossed thin ribbons.
func _catenary(p0: Vector3, p1: Vector3, sag: float, r: float) -> void:
	var L := p0.distance_to(p1)
	if L < 0.5:
		return
	var n := clampi(int(L / 2.5), 4, 16)
	var d := (p1 - p0)
	d.y = 0.0
	var side := d.normalized().cross(Vector3.UP).normalized() * r * 1.6
	var upv := Vector3.UP * r * 1.6
	var prev := p0
	for k in range(1, n + 1):
		var f := float(k) / n
		var p := p0.lerp(p1, f) + Vector3.DOWN * sag * 4.0 * f * (1.0 - f)
		_wires.append_array([prev - side, p - side, p + side, prev - side, p + side, prev + side])
		_wires.append_array([prev - upv, p - upv, p + upv, prev - upv, p + upv, prev + upv])
		prev = p


func _flush_wires() -> void:
	if _wires.is_empty():
		return
	# split into chunks by position for culling
	var chunk := 6 * 2 * 16 * 40
	var k := 0
	while k < _wires.size():
		var part := _wires.slice(k, mini(k + chunk, _wires.size()))
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = part
		var nr := PackedVector3Array()
		nr.resize(part.size())
		nr.fill(Vector3.UP)
		arr[Mesh.ARRAY_NORMAL] = nr
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = "wires"
		mi.mesh = am
		mi.material_override = wire_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 450.0
		root.add_child(mi)
		k += chunk
	_wires = PackedVector3Array()


func _trees() -> void:
	for i in range(0, m, 9):
		var z: String = b.zones[i]
		if z != "avenue":
			continue
		# median trees
		if float(b.opp_r[i]) > 0.0 and i % 18 == 9:
			var mid: Vector3 = mp(i, 0.0, b.half_w[i] + b.sidewalk(i) * 0.5, 0.15)
			if _spot_free(mid, 5.0):
				_tree(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), mid))
		# left sidewalk trees (rail side)
		if i % 18 == 0 and not b.edge_open(i, -1.0):
			var p: Vector3 = mp(i, 0.0, -(b.half_w[i] + 1.3), 0.15)
			if _spot_free(p, 5.0):
				_tree(Transform3D(Basis.looking_at(-b.rights[i], Vector3.UP), p))


func _tree(xf: Transform3D) -> void:
	var sc := rng.randf_range(0.85, 1.1)
	var x := Transform3D(xf.basis.scaled(Vector3(sc, sc, sc)), xf.origin)
	_prop("tree_planter", x, Color(-1, 0, 0), Color(0, 0, 0, 0), 420.0, true)
	b.add_box_collider(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.35), Vector3(1.5, 0.7, 1.5))
	_lamp_spots.append(xf.origin)


func _bus_stops() -> void:
	var made := {}
	for i in range(30, m, 23):
		var z: String = b.zones[i]
		if not (z in ["avenue", "street", "harbor"]) or int(made.get(z, 0)) >= (2 if z == "avenue" else 1):
			continue
		var ok := true
		for k in range(-6, 7):
			var q := (i + k + m) % m
			if b.zones[q] != z or b.edge_open(q, -1.0) or absf(float(b.curv[q])) > 1.0 / 150.0 or float(b.jn_zone[q]) > 0.0:
				ok = false
				break
		if not ok:
			continue
		var r: Vector3 = -b.rights[i]
		var base: Vector3 = mp(i, 0.0, -(b.half_w[i] + 0.6 + 0.9), 0.15)
		if not _spot_free(base, 6.0):
			continue
		var xf := Transform3D(Basis.looking_at(r, Vector3.UP), base)
		var d := _prop("bus_stop", xf, Color(0.12, 0.3, 0.55), Color(rng.randf(), Kit.SIGN_LIGHTBOX, 0.55, 0), 300.0, true)
		var disc: Array = []
		for a in d["anchors"]:
			if a[0] == "sign_disc":
				disc = a
		if not disc.is_empty():
			var dx: Transform3D = xf * (disc[1] as Transform3D)
			_label("バス", 40, Color(0.05, 0.1, 0.4), true, Transform3D(dx.basis, dx.origin + dx.basis.z * 0.03), 120.0).pixel_size = 0.008
		var l := OmniLight3D.new()
		l.light_color = Color(0.9, 0.95, 1.0)
		l.light_energy = 1.2
		l.omni_range = 5.0
		l.transform = xf * Kit.anchor(d, "light")
		b.fade(l, 90.0)
		root.add_child(l)
		b.add_box_collider(Transform3D(xf.basis, xf.origin + Vector3.UP * 1.4 + xf.basis.z * -0.4), Vector3(4.4, 2.8, 1.0))
		_lamp_spots.append(base)
		made[z] = int(made.get(z, 0)) + 1
		b.road_text(root, "バス", mp(i, 6.0, -(b.half_w[i] - 1.6)), b.tans[i], 0.9)


## City guard pipes along the kerb around junctions (Yako-dori).
func _guard_pipes() -> void:
	for jn in b.junctions:
		if jn["zone"] != "street":
			continue
		var i: int = jn["i"]
		var mouth: float = jn["mouth"]
		for side: float in [-1.0, 1.0]:
			for e: float in [-1.0, 1.0]:
				for k in 3:
					var u := e * (mouth + 7.5 + k * 4.0)
					var ii := posmod(i + int(u / STEP), m)
					if b.edge_open(ii, side):
						continue
					var p: Vector3 = mp(i, u, side * (b.half_w[i] + 0.3), 0.15)
					if not _spot_free(p, 1.6):
						continue
					var t: Vector3 = mp(i, u + 1.0, 0.0) - mp(i, u, 0.0)
					var r: Vector3 = b.rights[ii] * side
					var basis := Basis(t.normalized() * -side, Vector3.UP, -r)
					var xf := Transform3D(basis, p)
					_prop("guardpipe_4m", xf, Color(0.85, 0.85, 0.82), Color(0, 0, 0, 0), 220.0, true)
					b.add_box_collider(Transform3D(basis, p + Vector3.UP * 0.5), Vector3(4.0, 1.0, 0.1))


## Sound walls on the outer (left) edge of the elevated expressway, every 4 m.
func _expressway_walls() -> void:
	var last := Vector3.INF
	for i in m:
		if b.zones[i] != "highway" or float(b.pts[i].y) < 6.0:
			last = Vector3.INF
			continue
		var p: Vector3 = mp(i, 0.0, -(b.half_w[i] + b.sidewalk(i)))
		if last != Vector3.INF and last.distance_to(p) < 4.0:
			continue
		var nx: Vector3 = mp(i, 4.0, -(b.half_w[i] + b.sidewalk(i)))
		var along := (nx - p)
		along.y = 0.0
		along = along.normalized()
		var r: Vector3 = b.rights[i]
		# +Z toward the carriageway, X along the wall
		r.y = 0.0
		r = r.normalized()
		var basis := Basis(Vector3.UP.cross(r).normalized(), Vector3.UP, r)
		var xf := Transform3D(basis, (p + nx) * 0.5)
		_prop("sound_wall", xf, Color(0.22, 0.3, 0.3), Color(0, 0, 0, 0), 700.0, false)
		last = p


## Guard pipes along the far edge of the avenue median (where the invisible wall stands).
func _median_fence() -> void:
	var last := Vector3.INF
	for i in m:
		if float(b.opp_r[i]) <= 0.0 or b.zones[i] != "avenue":
			last = Vector3.INF
			continue
		var p: Vector3 = mp(i, 0.0, b.half_w[i] + b.sidewalk(i) - 0.15, 0.15)
		if last != Vector3.INF and last.distance_to(p) < 4.0:
			continue
		var r: Vector3 = b.rights[i]
		r.y = 0.0
		r = r.normalized()
		var basis := Basis(Vector3.UP.cross(-r).normalized(), Vector3.UP, -r)   # +Z toward the race road
		_prop("guardpipe_4m", Transform3D(basis, p + basis.x * 2.0), Color(0.85, 0.85, 0.82), Color(0, 0, 0, 0), 260.0, false)
		last = p


func _ped_bridge(i: int) -> void:
	var t: Vector3 = b.tans[i]
	t.y = 0.0
	t = t.normalized()
	var r: Vector3 = b.rights[i]
	var p: Vector3 = b.pts[i]
	var xf := Transform3D(Basis(t, Vector3.UP, r), p)
	var d := _prop("ped_bridge", xf, Color(0.12, 0.3, 0.32), Color(rng.randf(), Kit.SIGN_BLUE, 0, 0), 900.0, true)
	var words := ["安全運転", "新海区", "夜光通り", "スピード落とせ"]
	for a in d["anchors"]:
		var nm := str(a[0])
		if nm.begins_with("sign_"):
			var ax: Transform3D = xf * (a[1] as Transform3D)
			_label(words[rng.randi() % words.size()], 64, Color(0.95, 0.95, 0.95), true, Transform3D(ax.basis, ax.origin + ax.basis.z * 0.03), 400.0).pixel_size = 0.0055
		elif nm == "light_1":
			var l := OmniLight3D.new()
			l.light_color = Color(0.9, 0.95, 1.0)
			l.light_energy = 2.0
			l.omni_range = 10.0
			l.transform = xf * (a[1] as Transform3D)
			b.fade(l, 160.0)
			root.add_child(l)


# --------------------------------------------------------------------------------------
# Lots, signs and parked cars (used by city.gd)
# --------------------------------------------------------------------------------------

func lot(base: Vector3, t: Vector3, r: Vector3, w: float, depth: float) -> void:
	var road: Material = b.road_mat()
	var a := base - t * w * 0.5 + Vector3.UP * 0.02
	var c := base + t * w * 0.5 + Vector3.UP * 0.02
	bag.quad_f(road, Vector3.UP, a, c, c + r * depth, a + r * depth, [Vector2(0, 0), Vector2(w, 0), Vector2(w, depth), Vector2(0, depth)], Vector2(50.0, 0.0), Color(0.7, 0.0, 0.0, 1.0))
	var n := int(w / 2.6)
	for k in n + 1:
		var lp := base + t * (-w * 0.5 + 0.5 + k * 2.6) + r * (depth * 0.55)
		_paint_rect(lp, r, 5.0, 0.12)
	# wheel stops
	for k in n:
		var lp := base + t * (-w * 0.5 + 0.5 + (k + 0.5) * 2.6) + r * (depth - 1.4)
		bag.box(b.mat("wall_paint"), Transform3D(Basis.looking_at(r, Vector3.UP), lp + Vector3.UP * 0.08), Vector3(1.6, 0.14, 0.18))


func p_sign(holder: Transform3D) -> void:
	bag.box(b.mat("dark_metal"), Transform3D(Basis(), holder.origin - Vector3.UP * 1.6), Vector3(0.12, 3.2, 0.12))
	bag.box(b.lit_panel(Color(0.1, 0.3, 1.0)), Transform3D(holder.basis, holder.origin + Vector3.UP * 0.2), Vector3(1.0, 1.9, 0.12))
