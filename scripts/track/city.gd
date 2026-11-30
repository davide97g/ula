extends RefCounted
## Places the GLB building kit around a built track (docs/world-assets.md):
##  - front rows along both sides of the race road, picked per zone for character
##    (Yako-dori: pencil / shops / zakkyo midrises with sign stacks; avenue: 70s offices,
##    department store, mansions, hotel and glass towers; harbour / docks: warehouses and
##    sheds; under the expressway: low shops and car parks; beside the tunnel: mid-rises),
##  - rows along the side roads of every junction, the shortcut alley, a second skyline row,
##  - per-instance tint / seed / lit ratio, rooftop kit pieces on roof_slot*, original sign
##    text (Label3D) on sign_* anchors of the buildings that face the road, aviation lights,
##    box collisions for every building near a road.
## All building geometry goes through Kit.Batch (MultiMesh per id + cell, LOD0/LOD1 switched
## per instance in the shaders).

const Kit := preload("res://scripts/track/kit.gd")
const Tracks := preload("res://scripts/track/tracks.gd")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const LATIN_FONT := preload("res://assets/fonts/RussoOne-Regular.ttf")
const STEP := 2.0
const OCC_CELL := 40.0
const LABEL_BUDGET := 540

const POOLS := {
	"street": [["pencil", 4.0], ["pencil_short", 3.0], ["shops2", 3.0], ["shops3", 2.0], ["midrise", 3.0],
		["midrise_tall", 1.0], ["mansion_low", 0.8], ["office70s_low", 0.6], ["parking", 0.35]],
	"avenue": [["office70s", 3.0], ["office70s_low", 2.0], ["dept_store", 0.9], ["mansion", 1.6], ["tower_hotel", 1.0],
		["tower_glass", 1.0], ["midrise_tall", 2.0], ["midrise", 1.0], ["parking", 0.4]],
	"harbor": [["warehouse", 3.0], ["harbor_shed", 2.0], ["parking", 0.5], ["office70s_low", 0.4]],
	"dock": [["warehouse", 3.0], ["harbor_shed", 2.2]],
	"low": [["shops2", 2.0], ["shops3", 1.5], ["mansion_low", 1.2], ["pencil_short", 1.2], ["pencil", 0.8], ["midrise", 0.8]],
	"over": [["mansion", 2.0], ["office70s_low", 2.0], ["midrise", 2.0], ["mansion_low", 1.0], ["midrise_tall", 1.0]],
	"side": [["pencil_short", 3.0], ["shops2", 3.0], ["shops3", 1.0], ["mansion_low", 1.5], ["midrise", 1.5], ["pencil", 1.5]],
	"alley": [["pencil_short", 3.0], ["shops2", 2.0], ["midrise", 1.0]],
	"sky_avenue": [["tower_glass", 2.0], ["tower_hotel", 2.0], ["office70s", 2.0], ["midrise_tall", 1.5], ["mansion", 1.5], ["dept_store", 0.5]],
	"sky_street": [["mansion", 2.0], ["mansion_low", 2.0], ["office70s_low", 1.5], ["midrise_tall", 1.5], ["office70s", 1.0], ["tower_hotel", 0.4]],
	"sky_harbor": [["warehouse", 3.0], ["harbor_shed", 2.0], ["parking", 0.6], ["office70s_low", 0.6]],
	"sky_dock": [["warehouse", 3.0], ["harbor_shed", 2.0]],
	"sky_highway": [["mansion", 2.0], ["office70s", 1.5], ["tower_hotel", 0.8], ["midrise_tall", 1.5], ["tower_glass", 0.6]],
}
const GAPS := {"street": [0.2, 0.4], "avenue": [2.0, 7.0], "harbor": [8.0, 16.0], "dock": [5.0, 12.0], "low": [4.0, 11.0],
	"over": [1.0, 4.0], "side": [0.2, 0.6], "alley": [0.3, 1.0]}
const SETBACK := {"street": 0.25, "avenue": 0.8, "harbor": 5.0, "dock": 3.5, "low": 3.0, "over": 0.6, "side": 0.25, "alley": 0.3}
const TINTS := {
	"street": [Color(1.0, 0.93, 0.84), Color(0.82, 0.84, 0.9), Color(1.05, 0.9, 0.86), Color(0.66, 0.64, 0.62),
		Color(0.96, 0.95, 0.92), Color(0.86, 0.74, 0.6), Color(0.78, 0.86, 0.8)],
	"avenue": [Color(0.86, 0.89, 0.96), Color(0.7, 0.72, 0.78), Color(1.0, 0.97, 0.92), Color(0.55, 0.57, 0.62), Color(0.92, 0.86, 0.78)],
	"harbor": [Color(0.55, 0.75, 0.88), Color(0.92, 0.55, 0.42), Color(0.6, 0.8, 0.62), Color(0.96, 0.92, 0.84), Color(0.74, 0.75, 0.78)],
	"residential": [Color(1.0, 0.95, 0.88), Color(0.93, 0.9, 0.96), Color(0.84, 0.81, 0.77), Color(0.98, 0.98, 0.96)],
}
const LOD_FAR := {"tower_glass": 420.0, "tower_hotel": 420.0, "dept_store": 360.0, "station": 360.0, "office70s": 300.0,
	"midrise_tall": 260.0, "mansion": 260.0, "parking": 240.0, "warehouse": 240.0, "harbor_shed": 220.0}

var b                          ## track builder
var rng: RandomNumberGenerator
var bat
var signs: Node3D
var _occ := {}
var _keep := {}
var labels := 0
var placed := 0
var _pool_cache := {}


func build(builder: Node3D) -> void:
	b = builder
	rng = b.rng()
	bat = Kit.Batch.new()
	var node := Node3D.new()
	node.name = "City"
	b.add_child(node)
	signs = Node3D.new()
	signs.name = "Signs"
	b.add_child(signs)
	_index_keepouts()
	# The station sits on the avenue rail viaduct (dressing reserved its slot).
	if b.get("station_xf") is Transform3D and b.station_xf != Transform3D():
		_place(b.station_xf, "station", "avenue", "front", -1, 0.0, true)
	for side: float in [-1.0, 1.0]:
		_front_row(side)
	for jn in b.junctions:
		for s in jn["sides"]:
			_side_road_rows(jn, float(s))
	for slot in b.alley_slots:
		_alley(slot)
	_skyline()
	var n_mm: int = bat.flush(node)
	print("[city] %d buildings, %d labels, %d multimeshes" % [placed, labels, n_mm])


# --------------------------------------------------------------------------------------
# Occupancy (oriented footprints) + keep-out index
# --------------------------------------------------------------------------------------

func _index_keepouts() -> void:
	for k in (b.keepouts as Array).size():
		var r: Rect2 = b.keepouts[k]
		for cx in range(floori(r.position.x / OCC_CELL), floori(r.end.x / OCC_CELL) + 1):
			for cz in range(floori(r.position.y / OCC_CELL), floori(r.end.y / OCC_CELL) + 1):
				var c := Vector2i(cx, cz)
				if not _keep.has(c):
					_keep[c] = []
				_keep[c].append(k)


func _in_keepout(r: Rect2) -> bool:
	for cx in range(floori(r.position.x / OCC_CELL), floori(r.end.x / OCC_CELL) + 1):
		for cz in range(floori(r.position.y / OCC_CELL), floori(r.end.y / OCC_CELL) + 1):
			for k in _keep.get(Vector2i(cx, cz), []):
				if (b.keepouts[k] as Rect2).intersects(r):
					return true
	return false


## Footprint rectangle in world XZ: centre, unit x axis, half extents.
func _obb(xf: Transform3D, mn: Vector3, mx: Vector3, shrink := 0.15) -> Array:
	var c3 := xf * ((mn + mx) * 0.5)
	var ax := Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
	var half := Vector2((mx.x - mn.x) * 0.5 - shrink, (mx.z - mn.z) * 0.5 - shrink)
	return [Vector2(c3.x, c3.z), ax, half]


func _obb_rect(o: Array) -> Rect2:
	var c: Vector2 = o[0]
	var ax: Vector2 = o[1]
	var ay := Vector2(-ax.y, ax.x)
	var h: Vector2 = o[2]
	var ex := absf(ax.x) * h.x + absf(ay.x) * h.y
	var ez := absf(ax.y) * h.x + absf(ay.y) * h.y
	return Rect2(c.x - ex, c.y - ez, ex * 2.0, ez * 2.0)


func _sat(a: Array, c: Array) -> bool:
	var axes := [a[1], Vector2(-a[1].y, a[1].x), c[1], Vector2(-c[1].y, c[1].x)]
	var d: Vector2 = c[0] - a[0]
	for ax: Vector2 in axes:
		var ra: float = absf(ax.dot(a[1])) * a[2].x + absf(ax.dot(Vector2(-a[1].y, a[1].x))) * a[2].y
		var rc: float = absf(ax.dot(c[1])) * c[2].x + absf(ax.dot(Vector2(-c[1].y, c[1].x))) * c[2].y
		if absf(ax.dot(d)) > ra + rc:
			return false
	return true


func _occ_free(o: Array) -> bool:
	var r := _obb_rect(o)
	for cx in range(floori(r.position.x / OCC_CELL), floori(r.end.x / OCC_CELL) + 1):
		for cz in range(floori(r.position.y / OCC_CELL), floori(r.end.y / OCC_CELL) + 1):
			for other in _occ.get(Vector2i(cx, cz), []):
				if _sat(o, other):
					return false
	return true


func _occ_add(o: Array) -> void:
	var r := _obb_rect(o)
	for cx in range(floori(r.position.x / OCC_CELL), floori(r.end.x / OCC_CELL) + 1):
		for cz in range(floori(r.position.y / OCC_CELL), floori(r.end.y / OCC_CELL) + 1):
			var c := Vector2i(cx, cz)
			if not _occ.has(c):
				_occ[c] = []
			_occ[c].append(o)


## Every footprint corner / edge midpoint clear of the race road (+ sidewalk) by `margin`.
func _clear(xf: Transform3D, mn: Vector3, mx: Vector3, margin: float) -> bool:
	for fx: float in [0.0, 0.5, 1.0]:
		for fz: float in [0.0, 0.5, 1.0]:
			var p := xf * Vector3(lerpf(mn.x, mx.x, fx), 0.0, lerpf(mn.z, mx.z, fz))
			if not b.clear_of_road(p, margin, 30.0):
				return false
	var c := xf * ((mn + mx) * 0.5)
	return b.clear_of_shortcuts(c, maxf(mx.x - mn.x, mx.z - mn.z) * 0.5)


func _pick(pool_key: String) -> String:
	var pool: Array = POOLS[pool_key]
	var tot := 0.0
	for e in pool:
		tot += float(e[1])
	var r := rng.randf() * tot
	for e in pool:
		r -= float(e[1])
		if r <= 0.0:
			return e[0]
	return pool[0][0]


# --------------------------------------------------------------------------------------
# Rows
# --------------------------------------------------------------------------------------

func _kind_at(i: int) -> String:
	var z: String = b.zones[i]
	match z:
		"tunnel":
			return "over"
		"highway":
			return "low"
	return z


func _front_row(side: float) -> void:
	var m: int = b.pts.size()
	var cur := 0.0
	var L: float = m * STEP
	while cur < L - 6.0:
		var i := int(cur / STEP) % m
		if b.edge_open(i, side):
			cur += STEP
			continue
		var kind := _kind_at(i)
		var done := false
		for attempt in 3:
			var id := _pick(kind)
			var d: Dictionary = Kit.building(id)
			if d.get("lod0") == null:
				continue
			var mn: Vector3 = d["bmin"]
			var mx: Vector3 = d["bmax"]
			var width: float = mx.x - mn.x
			var ic := int((cur + width * 0.5) / STEP) % m
			# the whole frontage must be one kind and not cross an opening
			var ok := true
			for k in range(0, int(width / STEP) + 1, 2):
				var q := int((cur + k * STEP) / STEP) % m
				if _kind_at(q) != kind or b.edge_open(q, side):
					ok = false
					break
			if not ok:
				continue
			var xf := _frame(ic, side, kind, d)
			if _try_place(xf, id, kind, "front", ic, side, d):
				cur += width + rng.randf_range(GAPS[kind][0], GAPS[kind][1])
				done = true
				break
		if not done:
			cur += 3.0 if kind in ["street", "side"] else 6.0
		elif kind == "street" and rng.randf() < 0.07:
			cur += _coin_parking(int(cur / STEP) % m, side)


## Building transform at sample ic: +Z faces the road, front of the footprint at the back
## of the sidewalk (+ setback); overhangs (signs, balconies) may reach over the sidewalk.
func _frame(ic: int, side: float, kind: String, d: Dictionary) -> Transform3D:
	var r: Vector3 = b.rights[ic] * side
	r.y = 0.0
	r = r.normalized()
	var basis := Basis.looking_at(r, Vector3.UP)          # -Z away from the road, +Z to it
	var sw: float = b.sidewalk(ic)
	var mx: Vector3 = d["bmax"]
	var mn: Vector3 = d["bmin"]
	var front: float = maxf(float(d["fd"]) * 0.5, mx.z - maxf(sw - 0.6, 0.0))
	var set: float = SETBACK.get(kind, 0.5) + float(b.setbacks.get("%s:%d" % [b.zones[ic], int(side)], 0.0))
	if side > 0.0 and float(b.opp_r[ic]) > 0.0:
		set += b.streets.OPP_AVE_W + b.streets.OPP_AVE_WALK + 0.4
	var off: float = b.half_w[ic] + sw + set + front
	var p: Vector3 = b.pts[ic] + r * off
	p.y = 0.0
	p -= basis.x * ((mn.x + mx.x) * 0.5)
	return Transform3D(basis, p)


func _try_place(xf: Transform3D, id: String, zone: String, kind: String, i: int, side: float, d: Dictionary, margin := -0.35) -> bool:
	var mn: Vector3 = d["bmin"]
	var mx: Vector3 = d["bmax"]
	var o := _obb(xf, mn, mx)
	if not _occ_free(o):
		return false
	if _in_keepout(_obb_rect(_obb(xf, mn, mx, 1.0))):
		return false
	# footprint (not the sidewalk overhangs) must stay off the road and sidewalk
	var fmn := Vector3(mn.x, 0, -float(d["fd"]) * 0.5)
	var fmx := Vector3(mx.x, 0, float(d["fd"]) * 0.5)
	if not _clear(xf, fmn, fmx, margin):
		return false
	_occ_add(o)
	_place(xf, id, zone, kind, i, side, kind in ["front", "side", "alley"])
	return true


## Instances the building (both LODs), its rooftop pieces, signs, lights and collision.
func _place(xf: Transform3D, id: String, zone: String, kind: String, i: int, side: float, near_road: bool) -> void:
	var d: Dictionary = Kit.building(id)
	placed += 1
	var tint := _tint(id, zone)
	var lit := _lit(id, zone)
	var sd := rng.randf()
	var mode := Kit.SIGN_GLYPHS
	if near_road and labels < LABEL_BUDGET and zone in ["street", "avenue", "over", "low", "side", "alley"]:
		mode = Kit.SIGN_LIGHTBOX if rng.randf() < 0.5 else Kit.SIGN_DARK
	var hue := rng.randf()
	var col := Color(tint.r, tint.g, tint.b, lit)
	var cu := Color(sd, mode, hue, 0.0)
	var far: float = LOD_FAR.get(id, 200.0)
	bat.add(id + "_0", d["lod0"], xf, col, cu, 200.0, 1, far)
	bat.add(id + "_1", d["lod1"], xf, col, cu, 800.0, 2, far, 0.0)
	b.placements.append({"kind": kind, "zone": zone, "id": id, "xf": xf, "size": Vector3(d["fw"], d["h"], d["fd"]), "i": i, "side": side})
	_roof(xf, id, d, zone, col, cu, far)
	for a in Kit.building_anchors(d, "light_red"):
		var p: Vector3 = xf * (a[1] as Transform3D).origin
		if p.y > 40.0:
			b.aircraft_light(p + Vector3.UP * 0.4)
	if near_road:
		var fw: float = d["fw"]
		var fd: float = d["fd"]
		var h: float = minf(float(d["h"]), 14.0)
		b.add_box_collider(Transform3D(xf.basis, xf * Vector3(0, h * 0.5, 0)), Vector3(fw, h, fd))
		if mode != Kit.SIGN_GLYPHS:
			_signs(xf, id, d, mode, zone)
		_lamps(xf, d, id)
		if zone == "street" and id in ["pencil", "pencil_short", "shops2", "midrise", "mansion_low"] and rng.randf() < 0.22:
			_vending(xf, d)
	elif id in ["warehouse", "harbor_shed"]:
		_signs(xf, id, d, Kit.SIGN_GLYPHS, zone)


func _tint(id: String, zone: String) -> Color:
	var pal: Array
	if id.begins_with("mansion"):
		pal = TINTS["residential"]
	elif id in ["warehouse", "harbor_shed"]:
		pal = TINTS["harbor"]
	elif zone in ["avenue", "sky_avenue"] or id.begins_with("tower") or id.begins_with("office"):
		pal = TINTS["avenue"]
	else:
		pal = TINTS["street"]
	var c: Color = pal[rng.randi() % pal.size()]
	var j := rng.randf_range(0.92, 1.06)
	return Color(c.r * j, c.g * j, c.b * j)


func _lit(id: String, zone: String) -> float:
	if id.begins_with("tower"):
		return rng.randf_range(0.5, 0.68)
	if id.begins_with("office"):
		return rng.randf_range(0.42, 0.6)
	if id.begins_with("mansion"):
		return rng.randf_range(0.28, 0.42)
	if id in ["warehouse", "harbor_shed"]:
		return rng.randf_range(0.08, 0.18)
	if zone == "avenue":
		return rng.randf_range(0.48, 0.6)
	return rng.randf_range(0.38, 0.52)


# --------------------------------------------------------------------------------------
# Rooftops, lamps, vending
# --------------------------------------------------------------------------------------

func _roof(xf: Transform3D, id: String, d: Dictionary, zone: String, col: Color, cu: Color, far: float) -> void:
	for a in Kit.building_anchors(d, "roof_slot"):
		var slot: Transform3D = a[1]
		var nm := str(a[0])
		var piece := ""
		var r := rng.randf()
		if id == "dept_store":
			piece = "rt_helipad" if r < 0.6 else "rt_billboard"
		elif id == "tower_glass":
			piece = "rt_antenna" if nm.ends_with("setback") else ("rt_cooling_tower" if r < 0.5 else "rt_ac_cluster")
		elif id == "tower_hotel":
			piece = "rt_antenna" if nm.ends_with("main") else "rt_ac_cluster"
		elif id.begins_with("mansion"):
			piece = "rt_water_tank" if r < 0.6 else "rt_ac_cluster"
		elif id.begins_with("office70s"):
			piece = ["rt_cooling_tower", "rt_ac_cluster", "rt_antenna", "rt_water_tank"][rng.randi() % 4]
		else:
			piece = "rt_water_tank" if r < 0.45 else ("rt_billboard" if r < 0.7 and zone in ["street", "avenue"] else ("rt_ac_cluster" if r < 0.9 else "rt_antenna"))
		var pd: Dictionary = Kit.building(piece)
		if pd.get("lod0") == null:
			continue
		var pxf := xf * Transform3D(Basis(), slot.origin)
		var big := piece in ["rt_helipad", "rt_billboard", "rt_antenna"]
		bat.add(piece, pd["lod0"], pxf, col, cu, 300.0 if big else 150.0, 0 if big else 1, far, 1400.0 if big else 0.0)
		if piece == "rt_antenna":
			b.aircraft_light(pxf * Vector3(0, 10.4, 0))
		elif piece == "rt_billboard" and cu.g > 0.5 and labels < LABEL_BUDGET:
			var sa := Kit.building_anchors(pd, "sign")
			if not sa.is_empty():
				var word: String = Tracks.OFFICE_ROOF[rng.randi() % Tracks.OFFICE_ROOF.size()]
				_label_on(pxf * (sa[0][1] as Transform3D), sa[0][2], word, false, int(cu.g), 700.0)


## A few real lights at entrance lamps (faded, unshadowed): the rest is emissive.
func _lamps(xf: Transform3D, d: Dictionary, id: String) -> void:
	if rng.randf() > 0.35:
		return
	for a in Kit.building_anchors(d, "lamp_"):
		var nm := str(a[0])
		if not (nm.begins_with("lamp_entrance") or nm.begins_with("lamp_shop") or nm.begins_with("lamp_door0") or nm == "lamp_soffit_2"):
			continue
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.82, 0.6)
		l.light_energy = 1.4
		l.omni_range = 7.0
		l.position = xf * ((a[1] as Transform3D).origin + Vector3.DOWN * 0.4)
		b.fade(l, 110.0)
		signs.add_child(l)
		return


func _vending(xf: Transform3D, d: Dictionary) -> void:
	if Kit.prop("vending_machine").get("mesh") == null:
		return
	var mn: Vector3 = d["bmin"]
	var fz: float = float(d["fd"]) * 0.5 + 0.42
	var n := rng.randi_range(2, 4)
	var x0 := mn.x + 0.7 if rng.randf() < 0.5 else float(d["bmax"].x) - 0.7 - (n - 1) * 1.04
	var cols := [Color(0.85, 0.08, 0.1), Color(0.1, 0.35, 0.85), Color(0.92, 0.92, 0.92), Color(0.08, 0.55, 0.3), Color(0.95, 0.55, 0.08)]
	for k in n:
		var vx := xf * Transform3D(Basis(), Vector3(x0 + k * 1.04, 0.0, fz))
		if not b.clear_of_road(vx.origin, -1.2, 30.0):
			return
		var vc: Color = cols[rng.randi() % cols.size()]
		bat.add("vending" + vc.to_html(), Kit.prop("vending_machine", "", vc)["mesh"], vx, Color.WHITE, Color(rng.randf(), 0.0, rng.randf(), 0), 300.0, 0, 0.0, 300.0)
	if rng.randf() < 0.5:
		var l := OmniLight3D.new()
		l.light_color = Color(0.85, 0.95, 1.0)
		l.light_energy = 1.0
		l.omni_range = 4.0
		l.position = xf * Vector3(x0 + (n - 1) * 0.52, 1.3, fz + 0.9)
		b.fade(l, 70.0)
		signs.add_child(l)


## Coin parking lot (a gap in the row): parked cars nose-in, low fence, lit "P" sign.
func _coin_parking(i: int, side: float) -> float:
	var depth := 13.0
	var n := rng.randi_range(3, 5)
	var w := n * 2.6 + 1.0
	var m: int = b.pts.size()
	var ic := (i + int(w * 0.5 / STEP)) % m
	for k in range(0, int(w / STEP) + 1):
		var q := (i + k) % m
		if _kind_at(q) != "street" or b.edge_open(q, side):
			return 0.0
	var r: Vector3 = b.rights[ic] * side
	var t: Vector3 = b.tans[ic]
	var base: Vector3 = b.pts[ic] + r * (b.half_w[ic] + b.sidewalk(ic) + 0.4)
	base.y = 0.0
	var basis := Basis.looking_at(r, Vector3.UP)
	var o := [Vector2(base.x + r.x * depth * 0.5, base.z + r.z * depth * 0.5), Vector2(basis.x.x, basis.x.z).normalized(), Vector2(w * 0.5, depth * 0.5)]
	if not _occ_free(o) or _in_keepout(_obb_rect(o)):
		return 0.0
	_occ_add(o)
	var kinds := ["kei", "hatch", "taxi", "minivan", "hatch", "kei"]
	var paints := [Color(0.92, 0.92, 0.9), Color(0.08, 0.08, 0.09), Color(0.55, 0.57, 0.6), Color(0.6, 0.06, 0.08), Color(0.12, 0.2, 0.4), Color(0.8, 0.75, 0.6)]
	for k in n:
		if rng.randf() < 0.2:
			continue
		var along: float = (k - (n - 1) * 0.5) * 2.6
		var kind: String = kinds[rng.randi() % kinds.size()]
		var p := base + t * along + r * (depth * 0.55)
		var heading := -r if rng.randf() < 0.7 else r            # nose in / reversed in
		b.add_parked(kind, Transform3D(Basis.looking_at(-heading, Vector3.UP), p), paints[rng.randi() % paints.size()], false)
	# lot surface + sign
	b.streets.lot(base, t, r, w, depth)
	var sp := base + t * (w * 0.5 - 0.5) + r * 0.6
	var holder := Transform3D(Basis.looking_at(-t * 0.0 + r, Vector3.UP), sp + Vector3.UP * 3.2)
	if labels < LABEL_BUDGET:
		var lb := _make_label("P", 200, Color(1, 1, 1), false)
		lb.pixel_size = 0.006
		lb.transform = Transform3D(Basis.looking_at(r, Vector3.UP), sp + Vector3.UP * 3.4 - r * 0.08)
		signs.add_child(lb)
		var lb2 := _make_label("空", 90, Color(0.3, 1.0, 0.4), true)
		lb2.pixel_size = 0.006
		lb2.transform = Transform3D(Basis.looking_at(r, Vector3.UP), sp + Vector3.UP * 2.55 - r * 0.08)
		signs.add_child(lb2)
		labels += 2
	b.streets.p_sign(holder)
	return w + 0.6


# --------------------------------------------------------------------------------------
# Side roads, alley, skyline
# --------------------------------------------------------------------------------------

func _side_road_rows(jn: Dictionary, s: float) -> void:
	var i: int = jn["i"]
	var r: Vector3 = b.rights[i] * s
	r.y = 0.0
	r = r.normalized()
	var t: Vector3 = b.tans[i]
	var w: float = jn["width"]
	var sw2: float = b.streets.SIDE_WALK
	var o: Vector3 = b.pts[i] + r * b.half_w[i]
	o.y = 0.0
	for e: float in [-1.0, 1.0]:
		# frontage line along the side road, buildings face it (+Z toward the side road)
		var face := -t * e
		var basis := Basis.looking_at(-face, Vector3.UP)
		var cur: float = b.sidewalk(i) + 1.0
		var first := true
		while cur < 92.0:
			var id := "shops3" if first and rng.randf() < 0.5 else _pick("side")
			var d: Dictionary = Kit.building(id)
			var mn: Vector3 = d["bmin"]
			var mx: Vector3 = d["bmax"]
			var width: float = mx.x - mn.x
			var front: float = maxf(float(d["fd"]) * 0.5, mx.z - (sw2 - 0.5))
			var lat: float = w * 0.5 + sw2 + 0.2 + front
			var p := o + r * (cur + width * 0.5) + t * e * lat
			p -= basis.x * ((mn.x + mx.x) * 0.5)
			var xf := Transform3D(basis, p)
			if _try_place(xf, id, "side", "side", i, s, d, 0.4):
				cur += width + rng.randf_range(0.2, 0.6)
			else:
				cur += 3.0
			first = false


func _alley(slot: Array) -> void:
	var p: Vector3 = slot[0]
	var face: Vector3 = slot[2]          # from the building toward the alley
	var id := _pick("alley")
	var d: Dictionary = Kit.building(id)
	var basis := Basis.looking_at(-face, Vector3.UP)
	var mn: Vector3 = d["bmin"]
	var mx: Vector3 = d["bmax"]
	var front: float = maxf(float(d["fd"]) * 0.5, mx.z - 0.6)
	var xf := Transform3D(basis, Vector3(p.x, 0.0, p.z) - face * front - basis.x * ((mn.x + mx.x) * 0.5))
	_try_place(xf, id, "alley", "alley", -1, 0.0, d, 1.0)


func _skyline() -> void:
	var m: int = b.pts.size()
	var dock: bool = b.layout.get("venue", "") == "drift"
	var tries := 300 if dock else 620
	for k in tries:
		var i := rng.randi() % m
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z: String = b.zones[i]
		var key := "sky_" + ("dock" if dock else ("harbor" if z == "harbor" else ("avenue" if z == "avenue" else ("highway" if z in ["highway", "tunnel"] else "street"))))
		var id := _pick(key)
		var d: Dictionary = Kit.building(id)
		if d.get("lod0") == null:
			continue
		var dist: float = b.half_w[i] + b.sidewalk(i) + rng.randf_range(36.0, 150.0)
		if side > 0.0 and float(b.opp_r[i]) > 0.0:
			dist += 16.0
		var r: Vector3 = b.rights[i] * side
		r.y = 0.0
		r = r.normalized()
		var p: Vector3 = b.pts[i] + r * dist
		p.y = 0.0
		var basis := Basis.looking_at(r.rotated(Vector3.UP, rng.randf_range(-0.25, 0.25)), Vector3.UP)
		var xf := Transform3D(basis, p)
		var mn: Vector3 = d["bmin"]
		var mx: Vector3 = d["bmax"]
		var o := _obb(xf, mn, mx, -1.0)
		if not _occ_free(o) or _in_keepout(_obb_rect(o)) or not _clear(xf, mn, mx, 6.0):
			continue
		_occ_add(o)
		_place(xf, id, key, "skyline", i, side, false)


# --------------------------------------------------------------------------------------
# Signs: original words on the sign_* anchors of the buildings that face the road
# --------------------------------------------------------------------------------------

func _signs(xf: Transform3D, id: String, d: Dictionary, mode: float, zone: String) -> void:
	var approach: Vector3 = Vector3.ZERO
	var dock := id in ["warehouse", "harbor_shed"]
	for a in Kit.building_anchors(d, "sign"):
		if labels >= LABEL_BUDGET:
			return
		var nm := str(a[0])
		var axf: Transform3D = xf * (a[1] as Transform3D)
		var ex: Dictionary = a[2]
		var word := ""
		var vis := 220.0
		if dock:
			if nm != "sign_number":
				continue
			word = ("%d号倉庫" % rng.randi_range(1, 28)) if rng.randf() < 0.6 else ("%s-%d" % [["A", "B", "C", "K", "S"][rng.randi() % 5], rng.randi_range(1, 24)])
			var l := _label_on(axf, ex, word, true, 0, 300.0)
			if l:
				l.modulate = Color(0.82, 0.82, 0.78)
				l.shaded = true
			continue
		# vertical boxes and corner signs: only the face looking at approaching cars
		var nrm: Vector3 = axf.basis.z
		if nm.ends_with("_L") or nm.ends_with("_R"):
			var tt := _road_dir_near(axf.origin)
			if nrm.dot(-tt) < 0.2:
				continue
		match id:
			"pencil", "pencil_short":
				if nm == "sign_shop":
					word = _rand(Tracks.SIGN_WORDS)
				else:
					if rng.randf() < 0.25:
						continue
					word = _short_word()
			"midrise", "midrise_tall":
				if nm.begins_with("sign_floor"):
					if rng.randf() < 0.4:
						continue
					word = "%sF %s" % [nm.trim_prefix("sign_floor"), _rand(Tracks.TENANT_WORDS)]
				elif nm.begins_with("sign_vert"):
					word = _rand(Tracks.SIGN_WORDS)
				else:
					word = _rand(Tracks.SIGN_WORDS)
			"shops2", "shops3":
				word = _rand(Tracks.SHORT_WORDS) if rng.randf() < 0.6 else _rand(Tracks.SIGN_WORDS)
			"office70s", "office70s_low":
				word = _rand(Tracks.OFFICE_ROOF)
				vis = 700.0
			"dept_store":
				var dn: Array = Tracks.DEPT_NAMES[rng.randi() % Tracks.DEPT_NAMES.size()]
				word = dn[0] if nm in ["sign_banner", "sign_crown"] else dn[1]
				vis = 900.0
			"tower_hotel":
				var hn: Array = Tracks.HOTEL_NAMES[rng.randi() % Tracks.HOTEL_NAMES.size()]
				word = hn[1] if nm.begins_with("sign_crown") else hn[0]
				vis = 1200.0 if nm.begins_with("sign_crown") else 300.0
			"tower_glass":
				word = _rand(Tracks.TOWER_NAMES)
				vis = 300.0
			"parking":
				word = "P" if nm == "sign_vert_front" else "駐車場"
				vis = 400.0
			"station":
				if nm.begins_with("sign_platform"):
					word = "しんかい"
				else:
					word = Tracks.STATION_NAME[0] if nm == "sign_entrance" else "%s  %s" % Tracks.STATION_NAME
				vis = 400.0
			_:
				word = _rand(Tracks.SIGN_WORDS)
		_label_on(axf, ex, word, word.unicode_at(0) > 255 or word.find("F ") > 0, int(mode), vis)


func _road_dir_near(p: Vector3) -> Vector3:
	var i: int = b.nearest_sample(p)
	return b.tans[i]


func _rand(arr: Array) -> String:
	return str(arr[rng.randi() % arr.size()])


func _short_word() -> String:
	for _k in 6:
		var w := _rand(Tracks.SHORT_WORDS)
		if w.length() <= 3:
			return w
	return "酒"


func _make_label(text: String, size: int, col: Color, jp: bool) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = JP_FONT if jp else LATIN_FONT
	l.font_size = size
	l.outline_size = 0
	l.modulate = col
	l.shaded = false
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_end = 220.0
	return l


## Text fitted to a sign panel (anchor +Z = outward normal). mode 1: dark ink on a lightbox,
## mode 2: neon on dark, 0: neon (glyph-mode buildings with an extra label).
func _label_on(axf: Transform3D, ex: Dictionary, word: String, jp: bool, mode: int, vis: float) -> Label3D:
	var w: float = float(ex.get("w", 2.0))
	var h: float = float(ex.get("h", 1.0))
	if w < 0.3 or h < 0.3:
		return null
	var vertical := h > w * 1.4
	var text := word
	var n := 0.0
	for ch in word:
		n += 1.0 if ch.unicode_at(0) > 255 else 0.62
	var fs := 96
	var px := 0.01
	if vertical:
		var chars := word.replace(" ", "")
		text = ""
		for ch in chars:
			text += ch + "\n"
		text = text.strip_edges()
		px = minf(h * 0.86 / (chars.length() * fs * 1.12), w * 0.72 / fs)
	else:
		px = minf(h * 0.7 / fs, w * 0.86 / (maxf(n, 1.0) * fs))
	var col: Color
	if mode == 1:
		col = [Color(0.05, 0.05, 0.08), Color(0.55, 0.02, 0.02), Color(0.02, 0.1, 0.4)][rng.randi() % 3]
	else:
		var pal: Array = b.ZONE_NEON.get("street", b.NEON_COLORS)
		col = (pal[rng.randi() % pal.size()] as Color) * 3.0
		col.a = 1.0
	var l := _make_label(text, fs, col, jp or vertical)
	l.pixel_size = px
	l.line_spacing = -fs * 0.1 if vertical else 0.0
	l.transform = Transform3D(axf.basis, axf.origin + axf.basis.z * 0.025)
	l.visibility_range_end = vis
	signs.add_child(l)
	labels += 1
	if mode != 1 and rng.randf() < 0.08:
		b.add_flicker(l, rng.randf() < 0.4)
	return l
