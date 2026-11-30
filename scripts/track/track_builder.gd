extends Node3D
## Builds a whole night circuit in code from a Tracks layout: road (wet asphalt shader),
## sidewalks + curbs, barriers and invisible city walls (collision), elevated deck with
## pillars, tunnel shell with lights, buildings with lit windows (merged per chunk), neon
## signs (Label3D, Noto Sans JP), street lamps, shortcuts (alleys with their own walls).
## District dressing, landmarks and road details live in dressing.gd; animated ambient
## life (trains, helicopter, searchlights, ships) in scripts/world/ambient_life.gd.
## Exposes the sampled centre line for race logic, AI, traffic and the minimap.
##
## Facing conventions (verified): Godot front faces are clockwise seen from outside
## (MeshBag handles it); Label3D text is readable from its local +Z side.

const Tracks := preload("res://scripts/track/tracks.gd")
const MeshBag := preload("res://scripts/track/mesh_bag.gd")
const PropBatch := preload("res://scripts/track/prop_batch.gd")
const Dressing := preload("res://scripts/track/dressing.gd")
const Streets := preload("res://scripts/track/streets.gd")
const City := preload("res://scripts/track/city.gd")
const Kit := preload("res://scripts/track/kit.gd")
const TILE_WALL := preload("res://shaders/tile_wall.gdshader")
const AmbientLife := preload("res://scripts/world/ambient_life.gd")
const ASPHALT := preload("res://shaders/asphalt.gdshader")
const BUILDING := preload("res://shaders/building.gdshader")
const BLINK := preload("res://shaders/blink.gdshader")
const LIGHT_DOTS := preload("res://shaders/light_dots.gdshader")
const CHEVRON := preload("res://shaders/chevron.gdshader")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const LATIN_FONT := preload("res://assets/fonts/RussoOne-Regular.ttf")

const STEP := 2.0           ## metres between centre-line samples
const CHUNK := 40           ## samples per mesh chunk

const NEON_COLORS := [Color(0.0, 0.9, 1.0), Color(1.0, 0.17, 0.84), Color(0.5, 0.25, 1.0),
	Color(0.24, 1.0, 0.43), Color(1.0, 0.25, 0.12), Color(1.0, 0.88, 0.0), Color(1.0, 0.55, 0.1),
	Color(1.0, 1.0, 1.0)]
## District neon palettes: each zone leans on its own colours so it reads at a glance.
const ZONE_NEON := {
	"street": [Color(1.0, 0.17, 0.84), Color(0.0, 0.9, 1.0), Color(1.0, 0.88, 0.0), Color(1.0, 0.25, 0.12), Color(0.5, 0.25, 1.0), Color(0.24, 1.0, 0.43)],
	"avenue": [Color(0.7, 0.88, 1.0), Color(0.0, 0.75, 1.0), Color(1.0, 1.0, 1.0), Color(0.5, 0.25, 1.0), Color(1.0, 0.17, 0.84)],
	"over": [Color(1.0, 0.17, 0.84), Color(0.24, 1.0, 0.43), Color(1.0, 0.88, 0.0), Color(0.0, 0.9, 1.0)],
	"harbor": [Color(1.0, 0.55, 0.1), Color(0.1, 1.0, 0.8), Color(1.0, 0.25, 0.12)],
	"dock": [Color(1.0, 0.55, 0.1), Color(0.1, 1.0, 0.8), Color(1.0, 0.88, 0.0)],
}
const ZONE_TONES := {
	"street": [Color(0.2, 0.17, 0.16), Color(0.24, 0.2, 0.18), Color(0.16, 0.15, 0.17), Color(0.28, 0.24, 0.2)],
	"avenue": [Color(0.14, 0.16, 0.2), Color(0.2, 0.22, 0.26), Color(0.1, 0.12, 0.15), Color(0.26, 0.27, 0.3)],
	"harbor": [Color(0.22, 0.28, 0.32), Color(0.3, 0.22, 0.18), Color(0.25, 0.25, 0.27), Color(0.18, 0.24, 0.2)],
	"dock": [Color(0.32, 0.34, 0.36), Color(0.36, 0.26, 0.2), Color(0.22, 0.3, 0.34), Color(0.3, 0.3, 0.26)],
}
const WALL_TONES := [Color(0.16, 0.16, 0.18), Color(0.2, 0.19, 0.18), Color(0.12, 0.13, 0.16),
	Color(0.24, 0.23, 0.22), Color(0.1, 0.1, 0.11), Color(0.18, 0.15, 0.14), Color(0.28, 0.28, 0.3)]

# --- sampled centre line (public) ---
var pts: PackedVector3Array = []      ## centre points
var tans: PackedVector3Array = []     ## unit tangents
var rights: PackedVector3Array = []   ## unit right vectors (flat)
var half_w: PackedFloat32Array = []
var zones: PackedStringArray = []
var dists: PackedFloat32Array = []    ## cumulative distance at each sample
var length := 0.0
var layout := {}
var track_id := ""
var racing_line: PackedVector3Array = []
var line_speed: PackedFloat32Array = []
var usable_l: PackedFloat32Array = [] ## drivable half width on the left (-rights) side (lane closures)
var usable_r: PackedFloat32Array = [] ## drivable half width on the right side
var curv: PackedFloat32Array = []     ## signed centre-line curvature 1/m (+ = turning right)
var shortcuts: Array = []             ## [{name, width, pts, tans, rights, length}] (alleys; AI ignores)
var rail_paths: Array = []            ## PackedVector3Array polylines of elevated rail lines (trains)
var closures: Array = []              ## [{i0, i1, side}] lane closures (construction)
var keepouts: Array[Rect2] = []       ## areas where the city must not place buildings
var setbacks := {}                    ## "zone:side" -> extra building setback (m)
var landmarks := {}                   ## name -> Vector3 (used by ambient life)
var side_streets: Array = []          ## [i, side] of the closed visual side streets
## Building footprints (kept for asset-swap passes; the geometry itself is merged):
## {kind: "front"/"skyline"/"alley"/"far_tower", zone, xf (centre at mid-height, -Z faces
## the road for "front"), size: Vector3(w, h, d), i (sample), side}
var placements: Array = []
var traffic: Node = null              ## set by scripts/world/traffic.gd when traffic runs
var build_ms := 0.0
var props: PropBatch
## Signalised junctions on the race road (side roads branching off). Each:
## {i: centre sample, sides: Array[float] (+1 right / -1 left), width: side-road width (m),
##  mouth: half length of the mouth along the main road (m), i_stop: sample of the race-direction
##  stop line, s_stop: lap distance of that stop line, phase: signal clock offset (s)}.
## signal_state(j) -> 0 green, 1 yellow, 2 red for traffic travelling the race direction.
var junctions: Array = []
## Opposite carriageways (visual only, beyond the median / a parallel deck): each
## {pts: PackedVector3Array centre line in ONCOMING travel order, width (m), lanes (int, all in
##  that direction, drive-on-left), elevated: bool, zone}. Never reachable by racers.
var opposite: Array = []
var opp_r: PackedFloat32Array = []    ## per sample: oncoming carriageway width beyond the right-hand median (0 = none)
var jn_zone: PackedFloat32Array = []  ## per sample: 0.5 junction approach, 1 inside a junction (road paint)
var ped_bridges: Array = []           ## sample indices of pedestrian bridges
var alley_slots: Array = []           ## [pos, tangent, face] building slots along the shortcut alley
var station_xf := Transform3D()       ## elevated station on the avenue rail line (identity = none)
var station_i := -1                   ## race sample beside the station
var kit_bat                           ## Kit.Batch for street props / parked cars
const SIGNAL_CYCLE := 34.0            ## s: green 0-19, yellow 19-22, red 22-34 (all-red included)

var _rng := RandomNumberGenerator.new()
var _grid := {}                       ## Vector2i cell -> Array of sample indices
var _road_mat: ShaderMaterial
var _bld_mat: ShaderMaterial
var _mats := {}
var _static: StaticBody3D
var _flicker: Array = []
var _spinners: Array = []             ## [Node3D, axis (local), rad/s]
var _sw: PackedFloat32Array = []      ## sidewalk width per sample (smoothed across zones)
var _open := {}                       ## i*2+side01 -> no wall (shortcut mouth)
var _drive := {}                      ## i*2+side01 -> flush driveway instead of kerb
var _mouth := {}                      ## i*2+side01 -> junction mouth (side road asphalt, no kerb/wall)
var streets: RefCounted
var _t := 0.0


func build(id: String, seed := 7) -> void:
	var t0 := Time.get_ticks_usec()
	track_id = id if Tracks.TRACKS.has(id) else "shinkai"
	layout = Tracks.TRACKS[track_id]
	_rng.seed = seed
	_make_materials()
	props = PropBatch.new()
	_sample_centre_line()
	_compute_usable()
	_static = StaticBody3D.new()
	_static.name = "Collision"
	add_child(_static)
	_prepare_shortcuts()
	var dress := Dressing.new()
	dress.prepare(self)
	streets = Streets.new()
	streets.plan(self)
	kit_bat = Kit.Batch.new()
	_build_ground()
	_build_road()
	_build_edges()
	_build_shortcuts()
	_build_elevated()
	_build_tunnel()
	City.new().build(self)
	streets.build(self)
	_compute_racing_line()
	dress.dress(self)
	var pn := Node3D.new()
	pn.name = "Props"
	add_child(pn)
	var n_props: int = props.count() + kit_bat.count()
	props.flush(pn)
	kit_bat.flush(pn)
	var amb := AmbientLife.new()
	amb.name = "AmbientLife"
	amb.track = self
	add_child(amb)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	print("[track] %s built in %.0f ms (%.0f m, %d samples, %d batched props, %d nodes, %d junctions, %d opposite)" % [track_id, build_ms, length,
		pts.size(), n_props, _count_nodes(self), junctions.size(), opposite.size()])


func _count_nodes(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count_nodes(ch)
	return c


func _process(delta: float) -> void:
	_t += delta
	if streets:
		streets.update(delta)
	for f in _flicker:
		var l: Label3D = f[0]
		if not is_instance_valid(l):
			continue
		var on: bool
		if f[4]:
			# broken tube: long dead spells, stuttering restarts
			var cyc := fmod(_t * 0.37 + f[2], 6.0)
			on = cyc > 2.2 or (cyc > 1.6 and sin(_t * 47.0 + f[2]) > 0.0)
		else:
			on = sin(_t * f[1] + f[2]) > -0.85 or fmod(_t + f[2], 5.0) > 0.25
		l.modulate = f[3] if on else f[3] * 0.12
	for s in _spinners:
		var n: Node3D = s[0]
		if is_instance_valid(n):
			n.rotate_object_local(s[1], s[2] * delta)


func add_spinner(n: Node3D, axis: Vector3, speed: float) -> void:
	_spinners.append([n, axis, speed])


func add_flicker(l: Label3D, broken := false) -> void:
	_flicker.append([l, _rng.randf_range(8.0, 23.0), _rng.randf() * 10.0, l.modulate, broken])


## Race-direction signal aspect at junction j: 0 green, 1 yellow, 2 red.
func signal_state(j: int) -> int:
	if j < 0 or j >= junctions.size():
		return 0
	var c := fposmod(_t + float(junctions[j]["phase"]), SIGNAL_CYCLE)
	if c < 19.0:
		return 0
	if c < 22.0:
		return 1
	return 2


## Seconds until the race-direction aspect of junction j changes.
func signal_time_left(j: int) -> float:
	if j < 0 or j >= junctions.size():
		return 99.0
	var c := fposmod(_t + float(junctions[j]["phase"]), SIGNAL_CYCLE)
	if c < 19.0:
		return 19.0 - c
	if c < 22.0:
		return 22.0 - c
	return SIGNAL_CYCLE - c


## District display name for a sample index (from layout["district"]).
func district_at(i: int) -> String:
	var d: Dictionary = layout.get("district", {})
	return str(d.get(zones[clampi(i, 0, zones.size() - 1)], ""))


# --------------------------------------------------------------------------------------
# Centre line
# --------------------------------------------------------------------------------------

func _sample_centre_line() -> void:
	var cp: Array = layout["points"]
	var n := cp.size()
	var curve := Curve3D.new()
	curve.bake_interval = 0.5
	var P: Array[Vector3] = []
	for c in cp:
		P.append(Vector3(c[0], c[1], c[2]))
	for i in n + 1:
		var p := P[i % n]
		var prev := P[(i - 1 + n) % n]
		var next := P[(i + 1) % n]
		var d1 := p.distance_to(prev)
		var d2 := p.distance_to(next)
		var t := (next - prev).normalized()
		curve.add_point(p, -t * d1 * 0.36, t * d2 * 0.36)
	length = curve.get_baked_length()
	var count := int(length / STEP)
	var ctrl_off: Array[float] = []
	for i in n:
		ctrl_off.append(curve.get_closest_offset(P[i]))
	ctrl_off.append(length)
	for s in count:
		var off := s * length / count
		pts.append(curve.sample_baked(off, true))
		dists.append(off)
		# interpolate width / zone from control points
		var k := 0
		while k < n and ctrl_off[k + 1] < off:
			k += 1
		k = mini(k, n - 1)
		var a: Array = cp[k]
		var b: Array = cp[(k + 1) % n]
		var t := clampf((off - ctrl_off[k]) / maxf(ctrl_off[k + 1] - ctrl_off[k], 0.01), 0.0, 1.0)
		var ts := smoothstep(0.0, 1.0, t)
		half_w.append(lerpf(a[3], b[3], ts) * 0.5)
		zones.append(a[4] if t < 0.5 else b[4])
	length = float(count) * length / count
	for i in pts.size():
		var t := (pts[(i + 1) % pts.size()] - pts[(i - 1 + pts.size()) % pts.size()]).normalized()
		tans.append(t)
		var r := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP).normalized()
		rights.append(r)
	# Smooth heights so ramps have no kinks.
	for _it in 30:
		var ys := PackedFloat32Array()
		ys.resize(pts.size())
		for i in pts.size():
			var m := pts.size()
			ys[i] = (pts[(i - 2 + m) % m].y + pts[(i - 1 + m) % m].y + pts[i].y + pts[(i + 1) % m].y + pts[(i + 2) % m].y) / 5.0
		for i in pts.size():
			pts[i].y = ys[i]
	for i in pts.size():
		var cell := _cell(pts[i])
		if not _grid.has(cell):
			_grid[cell] = []
		_grid[cell].append(i)
	# Sidewalk widths, smoothed across zone changes so the edge walls never step.
	var mm := pts.size()
	_sw.resize(mm)
	for i in mm:
		_sw[i] = _zone_sidewalk(zones[i])
	for _pass in 3:
		var tmp := _sw.duplicate()
		for i in mm:
			var acc := 0.0
			for k in range(-4, 5):
				acc += tmp[(i + k + mm) % mm]
			_sw[i] = acc / 9.0
	# Signed curvature (+ = right turn) over a 20 m baseline.
	var m := pts.size()
	curv.resize(m)
	for i in m:
		var a := tans[(i - 5 + m) % m]
		var b := tans[(i + 5) % m]
		curv[i] = (b - a).dot(rights[i]) / (STEP * 10.0)


func _compute_usable() -> void:
	var m := pts.size()
	usable_l.resize(m)
	usable_r.resize(m)
	for i in m:
		usable_l[i] = half_w[i]
		usable_r[i] = half_w[i]
	for c in layout.get("construction", []):
		var i0 := int(float(c["from"]) * m)
		var i1 := int(float(c["to"]) * m)
		var side: float = c.get("side", 1.0)
		var ok := true
		for i in range(i0, i1):
			if zones[i % m] != "avenue":
				ok = false
		if not ok:
			push_warning("construction zone %s is not on the avenue: skipped" % str(c))
			continue
		closures.append({"i0": i0, "i1": i1, "side": side})
		for i in range(i0 - 15, i1 + 16):
			var k := (i + m) % m
			var taper := clampf(minf(float(i - (i0 - 15)), float(i1 + 15 - i)) / 15.0, 0.0, 1.0)
			var cut := 3.8 * taper
			if side > 0:
				usable_r[k] = half_w[k] - cut
			else:
				usable_l[k] = half_w[k] - cut


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 24.0), floori(p.z / 24.0))


## Nearest centre sample to p (horizontal), optional only near a hint index.
func nearest_sample(p: Vector3, hint := -1, window := 60) -> int:
	var best := -1
	var bd := INF
	if hint >= 0:
		for k in range(-window, window + 1):
			var i := (hint + k + pts.size()) % pts.size()
			var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared() + absf(pts[i].y - p.y) * 4.0
			if d < bd:
				bd = d
				best = i
		return best
	var c := _cell(p)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for i in _grid.get(c + Vector2i(dx, dz), []):
				var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared() + absf(pts[i].y - p.y) * 4.0
				if d < bd:
					bd = d
					best = i
	if best < 0:
		for i in pts.size():
			var d := pts[i].distance_squared_to(p)
			if d < bd:
				bd = d
				best = i
	return best


## Horizontal clearance from p to every road edge (+margin). Used for placing props.
func clear_of_road(p: Vector3, margin: float, max_y := 9999.0) -> bool:
	var c := _cell(p)
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			for i in _grid.get(c + Vector2i(dx, dz), []):
				if pts[i].y > max_y:
					continue
				var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length()
				if d < half_w[i] + _sidewalk(i) + margin:
					return false
	return true


## Clear of shortcuts (alleys) too.
func clear_of_shortcuts(p: Vector3, margin: float) -> bool:
	for sc in shortcuts:
		var sp: PackedVector3Array = sc["pts"]
		var hw: float = sc["width"] * 0.5
		for k in range(0, sp.size(), 2):
			if Vector2(sp[k].x - p.x, sp[k].z - p.z).length() < hw + margin:
				return false
	return true


func in_keepout(p: Vector3, radius := 0.0) -> bool:
	var r := Rect2(p.x - radius, p.z - radius, radius * 2.0 + 0.01, radius * 2.0 + 0.01)
	for k in keepouts:
		if k.intersects(r):
			return true
	return false


func _sidewalk(i: int) -> float:
	return _sw[i]


func _zone_sidewalk(z: String) -> float:
	match z:
		"street":
			return 3.2
		"avenue":
			return 4.5
		"harbor":
			return 2.0
		"tunnel":
			return 1.0
		"dock":
			return 0.5
	return 0.6


func sidewalk(i: int) -> float:
	return _sidewalk(i)


func start_transform(slot: int) -> Transform3D:
	var off: float = layout.get("start_offset", 40.0)
	var i0 := int(off / STEP)
	var back := slot / 2 * 5   # rows of two, 10 m apart
	var i := (i0 - 4 - back + pts.size()) % pts.size()
	var side := -1.0 if slot % 2 == 0 else 1.0
	var p := pts[i] + rights[i] * side * half_w[i] * 0.38 + Vector3.UP * 0.5
	var fwd := tans[i]
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), p)


# --------------------------------------------------------------------------------------
# Materials
# --------------------------------------------------------------------------------------

func _make_materials() -> void:
	_road_mat = ShaderMaterial.new()
	_road_mat.shader = ASPHALT
	_road_mat.set_shader_parameter("wet", 0.85)
	_bld_mat = ShaderMaterial.new()
	_bld_mat.shader = BUILDING
	_mats["concrete"] = _std(Color(0.34, 0.34, 0.36), 0.8)
	_mats["concrete_dark"] = _std(Color(0.16, 0.16, 0.18), 0.85)
	_mats["sidewalk"] = _std(Color(0.2, 0.2, 0.22), 0.35)
	_mats["curb"] = _std(Color(0.42, 0.42, 0.44), 0.6)
	_mats["metal"] = _std(Color(0.45, 0.47, 0.5), 0.35, 0.8)
	_mats["dark_metal"] = _std(Color(0.08, 0.08, 0.09), 0.4, 0.6)
	_mats["ground"] = _std(Color(0.06, 0.06, 0.07), 0.3)
	_mats["sign_back"] = _std(Color(0.03, 0.03, 0.035), 0.5)
	_mats["green_sign"] = _emit(Color(0.02, 0.32, 0.16), 0.5)
	_mats["tunnel_wall"] = _std(Color(0.55, 0.52, 0.45), 0.5)
	var tile := ShaderMaterial.new()
	tile.shader = TILE_WALL
	_mats["tile"] = tile
	_mats["tunnel_dado"] = _std(Color(0.08, 0.2, 0.2), 0.25, 0.1)
	_mats["tunnel_lamp"] = _emit(Color(1.0, 0.62, 0.25), 6.0)
	_mats["lamp_head"] = _emit(Color(1.0, 0.9, 0.75), 8.0)
	_mats["sodium"] = _emit(Color(1.0, 0.55, 0.15), 7.0)
	_mats["red_light"] = _blink_mat(Color(1.0, 0.05, 0.03), 0.75, 0.45, 7.0)
	_mats["red_steady"] = _emit(Color(1.0, 0.05, 0.03), 6.0)
	_mats["glass_rail"] = _std(Color(0.1, 0.14, 0.18), 0.1, 0.5)
	_mats["wall_dock"] = _std(Color(0.46, 0.45, 0.43), 0.75)
	_mats["wall_paint"] = _std(Color(0.85, 0.65, 0.05), 0.5)
	_mats["wall_paint2"] = _std(Color(0.05, 0.05, 0.05), 0.5)
	_mats["tube"] = _emit(Color(0.85, 0.95, 1.0), 5.0)
	_mats["reflector"] = _emit(Color(1.0, 0.6, 0.15), 3.0)
	_mats["reflector_w"] = _emit(Color(0.9, 0.95, 1.0), 3.0)
	_mats["white_paint"] = _std(Color(0.8, 0.8, 0.78), 0.5)


func mat(key: String) -> Material:
	return _mats[key]


func _std(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func std(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	return _std(c, rough, metal)


func _emit(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c * 0.2
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func emit(c: Color, energy: float) -> StandardMaterial3D:
	return _neon_mat(c, energy)


func _blink_mat(c: Color, rate: float, duty: float, energy := 6.0, dbl := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BLINK
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("rate", rate)
	m.set_shader_parameter("duty", duty)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("double_flash", dbl)
	return m


func blink_mat(c: Color, rate: float, duty: float, energy := 6.0, dbl := false) -> ShaderMaterial:
	return _blink_mat(c, rate, duty, energy, dbl)


func road_mat() -> ShaderMaterial:
	return _road_mat


func collide(faces: PackedVector3Array) -> void:
	_collide(faces)


## Static parked / waiting vehicle (traffic GLB in a MultiMesh) with a box collider.
## xf: vehicle frame (origin between the axles on the ground, +Z = nose).
func add_parked(kind: String, xf: Transform3D, paint: Color, lit: bool) -> void:
	var d: Dictionary = Kit.vehicle(kind, lit)
	if d.get("body") == null:
		return
	var key := "%s_%s" % [kind, "lit" if lit else "off"]
	kit_bat.add("veh_" + key, d["body"], xf, Color.WHITE, paint, 320.0, 0, 0.0, 400.0, true)
	var ws: Array = d["wheels"]
	for k in 4:
		var wm: Mesh = d["wheel_l"] if k % 2 == 0 else d["wheel_r"]
		kit_bat.add("vwheel_%s_%d" % [kind, k % 2], wm, xf * Transform3D(Basis(), ws[k]), Color.WHITE, Color(0, 0, 0, 0), 320.0, 0, 0.0, 300.0)
	var h: float = d["h"]
	add_box_collider(Transform3D(xf.basis, xf * Vector3(0, h * 0.5 + 0.1, float(d["centre_z"]))), Vector3(float(d["w"]), h - 0.2, float(d["len"])))


func _collide(faces: PackedVector3Array) -> void:
	if faces.is_empty():
		return
	var cs := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(faces)
	cs.shape = sh
	_static.add_child(cs)


func add_box_collider(xf: Transform3D, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf
	_static.add_child(cs)


func _tri_quad(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	out.append_array([a, b, c, a, c, d])


func _side_key(i: int, side: float) -> int:
	return i * 2 + (1 if side > 0.0 else 0)


## True where the road edge is open (shortcut or junction mouth) on that side.
func edge_open(i: int, side: float) -> bool:
	var k := _side_key(i, side)
	return _open.has(k) or _drive.has(k) or _mouth.has(k)


func is_mouth(i: int, side: float) -> bool:
	return _mouth.has(_side_key(i, side))


func mark_mouth(i: int, side: float) -> void:
	_mouth[_side_key(i, side)] = true


# --------------------------------------------------------------------------------------
# Ground + road
# --------------------------------------------------------------------------------------

func _build_ground() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(3000, 3000)
	mi.mesh = pm
	mi.material_override = _mats["ground"]
	mi.position = Vector3(400, -0.08, 100)
	mi.name = "Ground"
	add_child(mi)
	var cs := CollisionShape3D.new()
	var ws := BoxShape3D.new()   # Jolt's WorldBoundary is finite (~2 km): use a big slab
	ws.size = Vector3(6000, 2, 6000)
	cs.shape = ws
	cs.position = Vector3(400, -1.1, 100)
	_static.add_child(cs)


func _lanes(i: int) -> float:
	match zones[i]:
		"avenue":
			return 3.0
		"highway":
			return 2.0
		"harbor":
			return 2.0
		"dock":
			return -1.0    # drift venue: no lane paint, rubber marks
	return 1.0


## Emits one road ribbon triangle pair (front face up) with the asphalt UV layout.
func _road_tri(s: SurfaceTool, l0: Vector3, r0: Vector3, r1: Vector3, l1: Vector3, hw0: float, hw1: float, v0: float, v1: float,
		uv2a: Vector2, uv2b: Vector2, tan: Vector3, ca := Color(0.7, 0, 0, 1), cb := Color(0.7, 0, 0, 1)) -> void:
	var nrm := (r0 - l0).cross(l1 - l0).normalized()
	if nrm.y < 0:
		nrm = -nrm
	# clockwise seen from above = front face up
	var verts := [l0, r1, r0, l0, l1, r1]
	var uvs := [Vector2(-hw0, v0), Vector2(hw1, v1), Vector2(hw0, v0), Vector2(-hw0, v0), Vector2(-hw1, v1), Vector2(hw1, v1)]
	var uv2s := [uv2a, uv2b, uv2a, uv2a, uv2b, uv2b]
	var cols := [ca, cb, ca, ca, cb, cb]
	for k in 6:
		s.set_normal(nrm)
		s.set_tangent(Plane(tan, 1.0))
		s.set_uv(uvs[k])
		s.set_uv2(uv2s[k])
		s.set_color(cols[k])
		s.add_vertex(verts[k])


## Road style per sample for the asphalt shader (COLOR.r * 10), junction zone, deck joints.
func _road_col(i: int) -> Color:
	var st := 0.0
	match zones[i]:
		"avenue":
			st = 1.0
		"harbor":
			st = 2.0
		"highway":
			st = 3.0
		"tunnel":
			st = 4.0
		"dock":
			st = 5.0
	var deck := 1.0 if zones[i] == "highway" and pts[i].y > 1.5 else 0.0
	var jz: float = jn_zone[i] if jn_zone.size() == pts.size() else 0.0
	return Color(st / 10.0, jz, deck, 1.0)


## Sidewalk style (sidewalk.gdshader UV2.x) and tactile strip offset per sample and side.
func _walk_style(i: int, side: float) -> Vector2:
	if side > 0.0 and opp_r.size() == pts.size() and opp_r[i] > 0.0:
		return Vector2(2.0, _sw[i])           # planted median
	match zones[i]:
		"street":
			return Vector2(0.0, 1.25)
		"avenue":
			return Vector2(1.0, 1.6)
	return Vector2(4.0, 0.0)


func _build_road() -> void:
	var m := pts.size()
	var bag := MeshBag.new()
	var col := PackedVector3Array()
	var node := Node3D.new()
	node.name = "Road"
	add_child(node)
	var walk: Material = streets.sidewalk_mat()
	for i in m:
		var j := (i + 1) % m
		var hw0 := half_w[i]
		var hw1 := half_w[j]
		var l0 := pts[i] - rights[i] * hw0
		var r0 := pts[i] + rights[i] * hw0
		var l1 := pts[j] - rights[j] * hw1
		var r1 := pts[j] + rights[j] * hw1
		_road_tri(bag.st(_road_mat), l0, r0, r1, l1, hw0, hw1, dists[i], dists[i] + STEP,
			Vector2(hw0, _lanes(i)), Vector2(hw1, _lanes(j)), tans[i], _road_col(i), _road_col(j))
		_tri_quad(col, l0, r0, r1, l1)
		# kerbs + raised sidewalks (flush driveway at shortcut mouths, nothing at junction
		# mouths: the street builder draws the corners there)
		var sw0 := _sidewalk(i)
		var sw1 := _sidewalk(j)
		var v0: float = dists[i]
		var v1: float = v0 + STEP
		for side: float in [-1.0, 1.0]:
			if _mouth.has(_side_key(i, side)):
				continue
			var e0: Vector3 = pts[i] + rights[i] * side * hw0
			var e1: Vector3 = pts[j] + rights[j] * side * hw1
			var o0: Vector3 = pts[i] + rights[i] * side * (hw0 + sw0)
			var o1: Vector3 = pts[j] + rights[j] * side * (hw1 + sw1)
			var out: Vector3 = rights[i] * side
			if _drive.has(_side_key(i, side)):
				bag.quad_f(walk, Vector3.UP, e0, e1, o1, o0, [Vector2(0, v0), Vector2(0, v1), Vector2(sw1, v1), Vector2(sw0, v0)], Vector2(4.0, 0.0))
				_tri_quad(col, e0, e1, o1, o0)
				continue
			var up := Vector3.UP * 0.15
			var ws := _walk_style(i, side)
			# kerb stone: face + 0.2 m top band
			var k0: Vector3 = e0 + rights[i] * side * 0.2
			var k1: Vector3 = e1 + rights[j] * side * 0.2
			bag.quad_f(walk, -out, e0, e1, e1 + up, e0 + up, [Vector2(0.0, v0), Vector2(0.0, v1), Vector2(0.15, v1), Vector2(0.15, v0)], Vector2(3.0, 0.0))
			bag.quad_f(walk, Vector3.UP, e0 + up, e1 + up, k1 + up, k0 + up, [Vector2(0.0, v0), Vector2(0.0, v1), Vector2(0.2, v1), Vector2(0.2, v0)], Vector2(3.0, 0.0))
			bag.quad_f(walk, Vector3.UP, k0 + up, k1 + up, o1 + up, o0 + up, [Vector2(0.2, v0), Vector2(0.2, v1), Vector2(sw1, v1), Vector2(sw0, v0)], ws)
			_tri_quad(col, e0, e1, e1 + up, e0 + up)
			_tri_quad(col, e0 + up, e1 + up, o1 + up, o0 + up)
			# outer edge: down to the ground (or to the oncoming carriageway beyond a median)
			var down := Vector3.DOWN * (0.15 if ws.x == 2.0 else 0.23)
			bag.quad_f(walk, out, o0 + up, o1 + up, o1 + up + down, o0 + up + down, [Vector2(0.0, v0), Vector2(0.0, v1), Vector2(0.2, v1), Vector2(0.2, v0)], Vector2(3.0, 0.0))
		if i % CHUNK == CHUNK - 1 or i == m - 1:
			bag.flush(node, "road_%d" % (i / CHUNK))
	_collide(col)


## Edges: concrete barriers on highway/tunnel/harbor, tall concrete drift walls on the
## dock venue, invisible tall walls behind city sidewalks (the buildings are visual only),
## all with collision. Gaps where a shortcut leaves the road.
func _build_edges() -> void:
	var m := pts.size()
	var bag := MeshBag.new()
	var col := PackedVector3Array()
	var node := Node3D.new()
	node.name = "Edges"
	add_child(node)
	var rm := BoxMesh.new()
	rm.size = Vector3(0.12, 0.06, 0.02)
	props.define("reflector", rm, _mats["reflector"], 220.0)
	props.define("reflector_w", rm, _mats["reflector_w"], 220.0)
	for i in m:
		var j := (i + 1) % m
		for side: float in [-1.0, 1.0]:
			if _open.has(_side_key(i, side)) or _mouth.has(_side_key(i, side)):
				continue
			var z := zones[i]
			var off0 := half_w[i] + _sidewalk(i)
			var off1 := half_w[j] + _sidewalk(j)
			var a: Vector3 = pts[i] + rights[i] * side * off0
			var b: Vector3 = pts[j] + rights[j] * side * off1
			var hgt: float = 1.1
			var visible: bool = z in ["highway", "harbor", "tunnel", "dock"]
			if not visible:
				hgt = 4.0
			if z == "dock":
				hgt = 1.6
			var inward: Vector3 = -rights[i] * side
			var top: Vector3 = Vector3.UP * hgt
			# collision wall
			_tri_quad(col, a + Vector3.UP * 0.1, b + Vector3.UP * 0.1, b + top, a + top)
			if z == "dock":
				_dock_wall(bag, i, j, side, a, b, hgt)
			elif visible and z == "highway" and side < 0.0 and pts[i].y >= 6.0:
				pass        # sound wall (GLB, streets.gd) stands on this edge
			elif visible:
				# jersey barrier: sloped faces toward the road + top
				var mat: Material = _mats["concrete"]
				var a1: Vector3 = a + Vector3.UP * 0.35 + inward * 0.12
				var b1: Vector3 = b + Vector3.UP * 0.35 - rights[j] * side * 0.12
				var a2: Vector3 = a + Vector3.UP * hgt + inward * 0.3
				var b2: Vector3 = b + Vector3.UP * hgt - rights[j] * side * 0.3
				var a3: Vector3 = a2 - inward * 0.3
				var b3: Vector3 = b2 + rights[j] * side * 0.3
				var ab: Vector3 = a + Vector3.UP * 0.12
				var bb: Vector3 = b + Vector3.UP * 0.12
				bag.qf(mat, inward, ab, bb, b1, a1)
				bag.qf(mat, inward + Vector3.UP * 0.2, a1, b1, b2, a2)
				bag.qf(mat, Vector3.UP, a2, b2, b3, a3)
				bag.qf(mat, -inward, a3, b3, b + Vector3.UP * 0.12, a + Vector3.UP * 0.12)
				# reflector every few metres (amber left, white right), batched
				if i % 4 == 0:
					var rp: Vector3 = a + Vector3.UP * 0.8 + inward * 0.24
					props.add("reflector" if side < 0 else "reflector_w", Transform3D(Basis.looking_at(tans[i], Vector3.UP), rp))
		if i % CHUNK == CHUNK - 1 or i == m - 1:
			bag.flush(node, "edge_%d" % (i / CHUNK))
	_collide(col)


## Drift-venue wall: vertical concrete face right at the road edge, yellow/black painted
## kerb band at the bottom, reflector studs.
func _dock_wall(bag: MeshBag, i: int, j: int, side: float, a: Vector3, b: Vector3, hgt: float) -> void:
	var inward: Vector3 = -rights[i] * side
	var out_a: Vector3 = rights[i] * side * 0.45
	var out_b: Vector3 = rights[j] * side * 0.45
	var up := Vector3.UP * hgt
	var band := Vector3.UP * 0.35
	var stripe_mat: Material = _mats["wall_paint"] if (i / 2) % 2 == 0 else _mats["wall_paint2"]
	bag.qf(stripe_mat, inward, a, b, b + band, a + band)
	bag.qf(_mats["wall_dock"], inward, a + band, b + band, b + up, a + up)
	bag.qf(_mats["wall_dock"], Vector3.UP, a + up, b + up, b + up + out_b, a + up + out_a)
	bag.qf(_mats["wall_dock"], -inward, a + out_a, b + out_b, b + up + out_b, a + up + out_a)
	if i % 5 == 0:
		var rp: Vector3 = a + Vector3.UP * 1.0 + inward * 0.02
		props.add("reflector" if side < 0 else "reflector_w", Transform3D(Basis.looking_at(tans[i], Vector3.UP), rp))


# --------------------------------------------------------------------------------------
# Shortcuts: alleys that leave the main road through a gap in its edge and rejoin it.
# --------------------------------------------------------------------------------------

func _prepare_shortcuts() -> void:
	for sc in layout.get("shortcuts", []):
		var raw: Array = sc["points"]
		var w: float = sc.get("width", 7.0)
		var P: Array[Vector3] = []
		for q in raw:
			P.append(Vector3(q[0], 0, q[1]))
		for e: int in [0, P.size() - 1]:
			var i := nearest_sample(P[e])
			var side := signf((P[e] - pts[i]).dot(rights[i]))
			if side == 0.0:
				side = 1.0
			var y := pts[i].y
			P[e] = pts[i] + rights[i] * side * (half_w[i] - 0.3)
			P[e].y = y
		var curve := Curve3D.new()
		curve.bake_interval = 0.5
		var n := P.size()
		for k in n:
			var prev := P[maxi(k - 1, 0)]
			var next := P[mini(k + 1, n - 1)]
			var t := (next - prev).normalized()
			var d1 := P[k].distance_to(prev)
			var d2 := P[k].distance_to(next)
			curve.add_point(P[k], -t * d1 * 0.36, t * d2 * 0.36)
		var L := curve.get_baked_length()
		var cnt := int(L / STEP)
		var sp := PackedVector3Array()
		var st := PackedVector3Array()
		var sr := PackedVector3Array()
		for k in cnt + 1:
			sp.append(curve.sample_baked(L * k / cnt, true))
		for k in sp.size():
			var t := (sp[mini(k + 1, sp.size() - 1)] - sp[maxi(k - 1, 0)])
			t.y = 0.0
			t = t.normalized()
			st.append(t)
			sr.append(t.cross(Vector3.UP).normalized())
		shortcuts.append({"name": sc.get("name", ""), "width": w, "pts": sp, "tans": st, "rights": sr, "length": L})
		for k in range(0, sp.size(), 3):
			keepouts.append(Rect2(sp[k].x - w * 0.5 - 9.0, sp[k].z - w * 0.5 - 9.0, w + 18.0, w + 18.0))
		# Gaps in the main road's walls + flush driveways where the alley crosses them.
		for k in sp.size():
			var c := _cell(sp[k])
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					for i in _grid.get(c + Vector2i(dx, dz), []):
						for side: float in [-1.0, 1.0]:
							var wall: Vector3 = pts[i] + rights[i] * side * (half_w[i] + _sidewalk(i))
							var mid: Vector3 = pts[i] + rights[i] * side * (half_w[i] + _sidewalk(i) * 0.5)
							if Vector2(wall.x - sp[k].x, wall.z - sp[k].z).length() < w * 0.5 + 0.6:
								_open[_side_key(i, side)] = true
							if Vector2(mid.x - sp[k].x, mid.z - sp[k].z).length() < w * 0.5 + 2.0:
								_drive[_side_key(i, side)] = true


func _build_shortcuts() -> void:
	for sc in shortcuts:
		var node := Node3D.new()
		node.name = "Shortcut"
		add_child(node)
		var sp: PackedVector3Array = sc["pts"]
		var st: PackedVector3Array = sc["tans"]
		var sr: PackedVector3Array = sc["rights"]
		var w: float = sc["width"]
		var hw := w * 0.5
		var n := sp.size()
		var bag := MeshBag.new()
		var col := PackedVector3Array()
		var park0 := int(n * 0.3)
		var park1 := int(n * 0.72)
		var lift := Vector3.UP * 0.02
		for k in n - 1:
			var l0 := sp[k] - sr[k] * hw + lift
			var r0 := sp[k] + sr[k] * hw + lift
			var l1 := sp[k + 1] - sr[k + 1] * hw + lift
			var r1 := sp[k + 1] + sr[k + 1] * hw + lift
			_road_tri(bag.st(_road_mat), l0, r0, r1, l1, hw, hw, k * STEP, (k + 1) * STEP, Vector2(hw, 0.0), Vector2(hw, 0.0), st[k])
			_tri_quad(col, l0, r0, r1, l1)
			# walls (collision) once clear of the main road; visible blocks outside the car park
			for side: float in [-1.0, 1.0]:
				var a: Vector3 = sp[k] + sr[k] * side * (hw + 0.3)
				var b: Vector3 = sp[k + 1] + sr[k + 1] * side * (hw + 0.3)
				a.y = 0.0
				b.y = 0.0
				if not clear_of_road(a, -0.8) or not clear_of_road(b, -0.8):
					continue
				var top := Vector3.UP * 4.0
				_tri_quad(col, a, b, b + top, a + top)
				var in_park := k >= park0 and k <= park1
				if in_park:
					# low yellow kerb in the car park; pillars carry the slabs
					bag.qf(_mats["wall_paint"], -sr[k] * side, a, b, b + Vector3.UP * 0.3, a + Vector3.UP * 0.3)
					bag.qf(_mats["wall_paint"], Vector3.UP, a + Vector3.UP * 0.3, b + Vector3.UP * 0.3, b + Vector3.UP * 0.3 + sr[k] * side * 0.3, a + Vector3.UP * 0.3 + sr[k] * side * 0.3)
				elif k % 5 == 0 and clear_of_road(sp[k] + sr[k] * side * (hw + 6.0), 1.5):
					alley_slots.append([sp[k] + st[k] * 5.0 + sr[k] * side * (hw + 0.6), st[k], -sr[k] * side])
					if _rng.randf() < 0.6:
						var lp: Vector3 = sp[k] + sr[k] * side * (hw + 0.3) + st[k] * 3.0
						lp.y = _rng.randf_range(3.0, 6.0)
						var lbl := _neon_label(Tracks.SIGN_WORDS[_rng.randi() % Tracks.SIGN_WORDS.size()], 90, _zone_color("street"), true)
						lbl.position = lp
						lbl.basis = Basis.looking_at(sr[k] * side, Vector3.UP)    # +Z faces the alley
						node.add_child(lbl)
						if _rng.randf() < 0.3:
							add_flicker(lbl, true)
		bag.flush(node, "alley")
		_collide(col)
		_build_car_park(node, sc, park0, park1)
		# painted stop line + text before the exit merges into the main road
		var ke := n - 8
		var stop := MeshBag.new()
		var y := Vector3.UP * 0.035
		stop.qf(_mats["white_paint"], Vector3.UP, sp[ke] - sr[ke] * hw + y, sp[ke] + sr[ke] * hw + y,
			sp[ke] + sr[ke] * hw + st[ke] * 0.45 + y, sp[ke] - sr[ke] * hw + st[ke] * 0.45 + y)
		stop.flush(node, "stopline", false)
		road_text(node, Tracks.ROAD_TEXT["stop"], sp[ke - 4], st[ke - 4])
		road_text(node, Tracks.ROAD_TEXT["slow"], sp[8], st[8])


## Multi-storey car park the alley runs through: slabs, pillars, fluorescent tubes,
## parking-bay lines, lit "P" signs at both entrances.
func _build_car_park(parent: Node3D, sc: Dictionary, k0: int, k1: int) -> void:
	var sp: PackedVector3Array = sc["pts"]
	var st: PackedVector3Array = sc["tans"]
	var sr: PackedVector3Array = sc["rights"]
	var hw: float = sc["width"] * 0.5
	var bag := MeshBag.new()
	var levels := [3.6, 6.9, 10.2, 13.5]
	var outer := hw + 13.0
	var conc: Material = _mats["concrete"]
	for k in range(k0, k1, 4):
		var kk := mini(k + 4, k1)
		var c: Vector3 = (sp[k] + sp[kk]) * 0.5
		c.y = 0.0
		var t: Vector3 = st[k]
		var r: Vector3 = sr[k]
		var seg_len := sp[k].distance_to(sp[kk]) + 0.3
		var basis := Basis.looking_at(t, Vector3.UP)
		for li in levels.size():
			var y: float = levels[li]
			bag.box(conc, Transform3D(basis, c + Vector3.UP * y), Vector3(outer * 2.0, 0.35, seg_len))
			# parapet bands on the outer faces
			for side: float in [-1.0, 1.0]:
				bag.box(_mats["concrete_dark"], Transform3D(basis, c + r * side * outer + Vector3.UP * (y + 0.6)), Vector3(0.3, 1.0, seg_len))
			# fluorescent tubes under each slab (across the lane over the alley)
			if k % 8 == 0:
				for x: float in [-outer + 3.0, -hw - 4.0, 0.0, hw + 4.0, outer - 3.0]:
					var across: bool = absf(x) < 0.1
					bag.box(_mats["tube"], Transform3D(basis, c + r * x + Vector3.UP * (y - 0.24)), Vector3(1.4 if across else 0.12, 0.06, 0.12 if across else 1.4))
		for side: float in [-1.0, 1.0]:
			# pillars along the alley and at the outer edge
			for x: float in [hw + 0.9, outer - 0.4]:
				bag.box(conc, Transform3D(basis, c + r * side * x + Vector3.UP * levels[-1] * 0.5), Vector3(0.7, levels[-1], 0.7))
			# bay lines on the ground floor beyond the pillars
			for b in 3:
				var bp: Vector3 = c + r * side * (hw + 4.0) + t * (b - 1) * 2.6 + Vector3.UP * 0.03
				bag.box(_mats["white_paint"], Transform3D(basis, bp), Vector3(5.0, 0.01, 0.12))
		if k % 8 == 0:
			var l := OmniLight3D.new()
			l.light_color = Color(0.8, 0.95, 1.0)
			l.light_energy = 1.6
			l.omni_range = 11.0
			l.position = c + Vector3.UP * 3.0
			_fade(l, 120.0)
			parent.add_child(l)
	bag.flush(parent, "carpark")
	# "P" signs at both ends of the structure, facing the approaching cars
	for k: int in [k0, k1]:
		var p: Vector3 = sp[k]
		var toward: Vector3 = -st[k] if k == k0 else st[k]
		var holder := Node3D.new()
		holder.position = Vector3(p.x, 0.0, p.z) + sr[k] * (hw + 2.5) + Vector3.UP * 5.2
		holder.basis = Basis.looking_at(-toward, Vector3.UP)     # +Z toward the drivers
		parent.add_child(holder)
		var panel := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.4, 2.4, 0.2)
		panel.mesh = bm
		panel.material_override = _neon_mat(Color(0.05, 0.25, 1.0), 2.0)
		holder.add_child(panel)
		var lp := _neon_label("P", 260, Color(1, 1, 1), false)
		lp.position = Vector3(0, 0, 0.12)
		holder.add_child(lp)
		var lt := _neon_label("駐車場  空", 80, Color(0.3, 1.0, 0.4), true)
		lt.position = Vector3(0, -1.7, 0.12)
		holder.add_child(lt)
	var title := _neon_label(str(sc.get("name", "")), 120, Color(1.0, 0.88, 0.2), true)
	var km := (k0 + k1) / 2
	title.position = Vector3(sp[km].x, 0, sp[km].z) - sr[km] * (hw + 13.4) + Vector3.UP * 8.0
	title.basis = Basis.looking_at(sr[km], Vector3.UP)      # +Z faces outward (-sr side)
	title.visibility_range_end = 500.0
	parent.add_child(title)


## Painted text lying on the road, readable when driving along `fwd`.
func road_text(parent: Node3D, text: String, p: Vector3, fwd: Vector3, scale := 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = JP_FONT
	l.font_size = 160
	l.pixel_size = 0.012 * scale
	l.modulate = Color(0.78, 0.78, 0.74, 0.92)
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_end = 160.0
	var f := Vector3(fwd.x, 0, fwd.z).normalized()
	var r := f.cross(Vector3.UP).normalized()
	# local X = right, Y = ahead (stretched like real road paint), Z = up (front face)
	l.basis = Basis(r, f * 2.2, Vector3.UP)
	l.position = p + Vector3.UP * 0.04
	parent.add_child(l)


# --------------------------------------------------------------------------------------
# Elevated deck + tunnel
# --------------------------------------------------------------------------------------

func _build_elevated() -> void:
	var m := pts.size()
	var bag := MeshBag.new()
	var node := Node3D.new()
	node.name = "Elevated"
	add_child(node)
	var last_pillar := -100
	for i in m:
		var j := (i + 1) % m
		if pts[i].y < 1.2 and pts[j].y < 1.2:
			continue
		var w0 := half_w[i] + _sidewalk(i) + 0.4
		var w1 := half_w[j] + _sidewalk(j) + 0.4
		var th := 1.4
		var la := pts[i] - rights[i] * w0
		var ra := pts[i] + rights[i] * w0
		var lb := pts[j] - rights[j] * w1
		var rb := pts[j] + rights[j] * w1
		var d := Vector3.DOWN * th
		var mat: Material = _mats["concrete_dark"]
		bag.qf(mat, Vector3.DOWN, la + d, ra + d, rb + d, lb + d)        # underside
		bag.qf(mat, rights[i], ra, rb, rb + d, ra + d)                   # right fascia
		bag.qf(mat, -rights[i], la, lb, lb + d, la + d)                  # left fascia
		# cool blue light line along both fascias
		if i % 2 == 0 and pts[i].y > 3.0:
			bag.qf(_mats["tube"], -rights[i], la + d * 0.55 - rights[i] * 0.02, lb + d * 0.55 - rights[j] * 0.02, lb + d * 0.45 - rights[j] * 0.02, la + d * 0.45 - rights[i] * 0.02)
			bag.qf(_mats["tube"], rights[i], ra + d * 0.55 + rights[i] * 0.02, rb + d * 0.55 + rights[j] * 0.02, rb + d * 0.45 + rights[j] * 0.02, ra + d * 0.45 + rights[i] * 0.02)
		if pts[i].y > 3.0 and i - last_pillar >= 16:
			last_pillar = i
			var h := pts[i].y - th
			var pb := Basis(Vector3.UP, atan2(tans[i].x, tans[i].z))     # local X across the road
			bag.box(_mats["concrete"], Transform3D(pb, Vector3(pts[i].x, h * 0.5, pts[i].z)), Vector3(2.2, h, 2.6))
			bag.box(_mats["concrete"], Transform3D(pb, Vector3(pts[i].x, h - 0.6, pts[i].z)), Vector3(w0 * 1.6, 1.2, 2.8))
			add_box_collider(Transform3D(pb, Vector3(pts[i].x, h * 0.5, pts[i].z)), Vector3(2.2, h, 2.6))
		if i % CHUNK == CHUNK - 1 or i == m - 1:
			bag.flush(node, "deck_%d" % (i / CHUNK))
	bag.flush(node, "deck_end")


func _build_tunnel() -> void:
	var m := pts.size()
	var bag := MeshBag.new()
	var node := Node3D.new()
	node.name = "Tunnel"
	add_child(node)
	var hgt: float = 6.5
	var fm := BoxMesh.new()
	fm.size = Vector3(0.22, 0.16, 1.3)
	var fmat := ShaderMaterial.new()
	fmat.shader = LIGHT_DOTS
	fmat.set_shader_parameter("mode", 3)
	fmat.set_shader_parameter("energy", 5.0)
	fmat.set_shader_parameter("speed", 0.6)
	props.define("tunnel_fixture", fm, fmat, 260.0)
	var run_i := 0
	for i in m:
		if zones[i] != "tunnel":
			continue
		run_i += 1
		var j := (i + 1) % m
		var w0 := half_w[i] + _sidewalk(i) + 0.2
		var w1 := half_w[j] + _sidewalk(j) + 0.2
		var la := pts[i] - rights[i] * w0
		var ra := pts[i] + rights[i] * w0
		var lb := pts[j] - rights[j] * w1
		var rb := pts[j] + rights[j] * w1
		var up := Vector3.UP * hgt
		var dado := Vector3.UP * 1.3
		var tile: Material = _mats["tile"]
		var v0: float = dists[i]
		var v1: float = v0 + STEP
		bag.quad_f(tile, -rights[i], ra, rb, rb + dado, ra + dado, [Vector2(v0, 0), Vector2(v1, 0), Vector2(v1, 1.3), Vector2(v0, 1.3)], Vector2(1, 0))
		bag.quad_f(tile, rights[i], la, lb, lb + dado, la + dado, [Vector2(v0, 0), Vector2(v1, 0), Vector2(v1, 1.3), Vector2(v0, 1.3)], Vector2(1, 0))
		bag.quad_f(tile, -rights[i], ra + dado, rb + dado, rb + up, ra + up, [Vector2(v0, 1.3), Vector2(v1, 1.3), Vector2(v1, hgt), Vector2(v0, hgt)], Vector2(0, 0))
		bag.quad_f(tile, rights[i], la + dado, lb + dado, lb + up, la + up, [Vector2(v0, 1.3), Vector2(v1, 1.3), Vector2(v1, hgt), Vector2(v0, hgt)], Vector2(0, 0))
		bag.qf(_mats["concrete_dark"], Vector3.DOWN, la + up, ra + up, rb + up, lb + up)
		var roof := Vector3.UP * (hgt + 3.0)
		bag.qf(_mats["concrete_dark"], Vector3.UP, la + roof, ra + roof, rb + roof, lb + roof)
		bag.qf(_mats["concrete_dark"], rights[i], ra + up, rb + up, rb + roof, ra + roof)
		bag.qf(_mats["concrete_dark"], -rights[i], la + up, lb + up, lb + roof, la + roof)
		# discrete sodium luminaires every 4 m: the classic passing-light rhythm
		if i % 2 == 0:
			for side: float in [-1.0, 1.0]:
				var p: Vector3 = pts[i] + rights[i] * side * (w0 - 0.12) + Vector3.UP * (hgt - 0.9)
				props.add("tunnel_fixture", Transform3D(Basis.looking_at(tans[i], Vector3.UP), p), Color(1.0, 0.56, 0.18),
					Color(float(run_i) / 60.0, 0, 0, 0))
		if i % 12 == 0:
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.6, 0.28)
			l.light_energy = 3.0
			l.omni_range = 16.0
			l.omni_attenuation = 1.2
			l.position = pts[i] + Vector3.UP * (hgt - 1.2)
			_fade(l, 160.0)
			node.add_child(l)
		if i % CHUNK == CHUNK - 1:
			bag.flush(node, "tunnel_%d" % (i / CHUNK))
	bag.flush(node, "tunnel_end")


func _fade(n: Node3D, dist: float) -> void:
	if n is Light3D:
		var l := n as Light3D
		l.distance_fade_enabled = true
		l.distance_fade_begin = dist
		l.distance_fade_length = 30.0
		l.shadow_enabled = false
	elif n is GeometryInstance3D:
		(n as GeometryInstance3D).visibility_range_end = dist
		(n as GeometryInstance3D).visibility_range_end_margin = 20.0
		(n as GeometryInstance3D).visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func fade(n: Node3D, dist: float) -> void:
	_fade(n, dist)


# --------------------------------------------------------------------------------------
# City: buildings + signs
# --------------------------------------------------------------------------------------

func _zone_color(zone: String) -> Color:
	var pal: Array = ZONE_NEON.get(zone, NEON_COLORS)
	return pal[_rng.randi() % pal.size()]


func zone_color(zone: String) -> Color:
	return _zone_color(zone)


func _tone(zone: String) -> Color:
	var pal: Array = ZONE_TONES.get(zone, WALL_TONES)
	return pal[_rng.randi() % pal.size()]


func building_mat() -> ShaderMaterial:
	return _bld_mat


func rng() -> RandomNumberGenerator:
	return _rng


func near_open(i: int, win: int) -> bool:
	return _near_open(i, win)


func near_closure(i: int) -> bool:
	return _near_closure(i)


func _near_open(i: int, win: int) -> bool:
	for k in range(-win, win + 1):
		var q := (i + k + pts.size()) % pts.size()
		if _open.has(q * 2) or _open.has(q * 2 + 1) or _drive.has(q * 2) or _drive.has(q * 2 + 1):
			return true
	return false


func _near_closure(i: int) -> bool:
	for c in closures:
		if i >= int(c["i0"]) - 25 and i <= int(c["i1"]) + 25:
			return true
	return false


func _rect_free(placed: Array[Rect2], r: Rect2) -> bool:
	for o in placed:
		if o.grow(0.5).intersects(r):
			return false
	return true


func _footprint_clear(p: Vector3, radius: float, margin: float) -> bool:
	for k in 9:
		var o := Vector3.ZERO
		if k > 0:
			var a: float = TAU * k / 8.0
			o = Vector3(cos(a), 0, sin(a)) * radius
		if not clear_of_road(p + o, margin, 30.0):
			return false
	return true


## Prop placement test for dressers: clear of roads, shortcuts and keep-outs.
func footprint_clear(p: Vector3, radius: float, margin: float) -> bool:
	return _footprint_clear(p, radius, margin) and clear_of_shortcuts(p, radius + margin)


func _neon_label(text: String, size: int, col: Color, jp: bool) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = JP_FONT if jp else LATIN_FONT
	l.font_size = size
	l.pixel_size = 0.01
	l.outline_size = 0
	l.modulate = col * 3.2
	l.modulate.a = 1.0
	l.shaded = false
	l.double_sided = false
	l.no_depth_test = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	l.visibility_range_end = 260.0
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l


func neon_label(text: String, size: int, col: Color, jp: bool) -> Label3D:
	return _neon_label(text, size, col, jp)


func _neon_mat(col: Color, energy: float) -> StandardMaterial3D:
	var key := "neon_%s_%d" % [col.to_html(), int(energy * 10)]
	if not _mats.has(key):
		_mats[key] = _emit(col, energy)
	return _mats[key]


func _lit_panel(col: Color) -> StandardMaterial3D:
	var key := "panel_%s" % col.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.9, 0.88)
		m.emission_enabled = true
		m.emission = Color(1, 0.97, 0.9).lerp(col, 0.15)
		m.emission_energy_multiplier = 1.6
		_mats[key] = m
	return _mats[key]


func lit_panel(col: Color) -> StandardMaterial3D:
	return _lit_panel(col)


## Blinking red obstruction light (batched).
func aircraft_light(p: Vector3) -> void:
	if not props.has("aircraft"):
		var sm := SphereMesh.new()
		sm.radius = 0.45
		sm.height = 0.9
		sm.radial_segments = 8
		sm.rings = 4
		props.define("aircraft", sm, _blink_mat(Color(1.0, 0.05, 0.03), 0.5, 0.35, 9.0), 2500.0)
	props.add("aircraft", Transform3D(Basis(), p), Color.WHITE, Color(_rng.randf(), 0, 0, 0))


# --------------------------------------------------------------------------------------
# Racing line for the AI
# --------------------------------------------------------------------------------------

func _compute_racing_line() -> void:
	var m := pts.size()
	var off := PackedFloat32Array()
	off.resize(m)
	for _it in 400:
		for i in m:
			var a: Vector3 = pts[(i - 3 + m) % m] + rights[(i - 3 + m) % m] * off[(i - 3 + m) % m]
			var b: Vector3 = pts[(i + 3) % m] + rights[(i + 3) % m] * off[(i + 3) % m]
			var mid := (a + b) * 0.5
			var target := (mid - pts[i]).dot(rights[i])
			off[i] = clampf(lerpf(off[i], target, 0.5), -(usable_l[i] - 2.0), usable_r[i] - 2.0)
	racing_line.resize(m)
	for i in m:
		racing_line[i] = pts[i] + rights[i] * off[i]
	# Speed profile from curvature, then braking pass backwards.
	line_speed.resize(m)
	for i in m:
		var a: Vector3 = racing_line[(i - 4 + m) % m]
		var b: Vector3 = racing_line[i]
		var c := racing_line[(i + 4) % m]
		var ab: Vector3 = b - a
		var bc := c - b
		var ang := absf(Vector2(ab.x, ab.z).angle_to(Vector2(bc.x, bc.z)))
		var seg := (ab.length() + bc.length()) * 0.5
		var radius := seg / maxf(ang, 0.0001)
		line_speed[i] = minf(sqrt(float(layout.get("ai_lat_acc", 11.5)) * radius), 95.0)
	for _pass in 2:
		for k in range(m * 2, 0, -1):
			var i := k % m
			var nxt := (i + 1) % m
			var vmax := sqrt(line_speed[nxt] * line_speed[nxt] + 2.0 * 10.5 * STEP)
			line_speed[i] = minf(line_speed[i], vmax)
