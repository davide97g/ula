extends "res://scripts/world/traffic.gd"
## Traffic on the real roads (corridor_track.gd), Italian style: drive on the right.
##
## Reuses Neon Run's traffic (models, IDM car following, lane changes, knocks, brake lights,
## indicators, honks) with these changes:
##  - race-direction vehicles keep to the right half of the road (lane 0 = next to the centre
##    line, lane 1 = kerb side on roads wide enough for two lanes per direction);
##  - oncoming vehicles drive the same road the other way, in the left half, and they are
##    solid (AnimatableBody3D): a head-on on the Statale ends badly;
##  - a window of vehicles travels with the player (WINDOW_AHEAD / WINDOW_BEHIND): those left
##    behind or too far ahead are recycled at the edge of the window, so a 14 km sprint never
##    holds more than a dozen vehicles;
##  - Italian fleet only (hatch, minivan, truck, bus, garbage truck), Italian bus boards;
##  - crashes are physical: when a racer touches a vehicle (car.gd -> crash()) it becomes a
##    RigidBody3D with its real mass and speed for a while, so both cars move by momentum
##    (and lift a little on a hard hit); once it settles upright on the road it drives on,
##    otherwise it stays as a wreck until the window leaves it behind.
## Speeds: track.zones "highway" (the Statale) x1.4, "street" x0.85 of each vehicle's cruise.

const WINDOW_AHEAD := 520.0
const WINDOW_BEHIND := 160.0
const SPAWN_CLEAR := 140.0           ## never pop a vehicle in closer than this to the player
const FLEET := {"hatch": 5, "minivan": 3, "truck": 1, "bus": 1, "garbage": 1}
const BOARDS := ["STAZIONE FS", "MONTECCHIO", "ALTAVILLA", "CREAZZO", "P.ZA CASTELLO", "DEPOSITO", "ALTE CECCATO", "OSPEDALE"]

var n_same := 6
var n_oncoming := 7
var _player_s := 0.0
var _closed := false


func _ready() -> void:
	_rng.seed = 1977
	if track == null:
		return
	track.set("traffic", self)
	_closed = bool(track.layout.get("closed", false))
	var t0 := Time.get_ticks_usec()
	_make_shared()
	n_same = int(round(6.0 * clampf(density, 0.0, 2.0)))
	n_oncoming = int(round(7.0 * clampf(density, 0.0, 2.0)))
	_player_s = float(track.layout.get("start_offset", 30.0))
	# Race direction: spread ahead of the grid (not on it).
	for k in n_same:
		var s := _spot(90.0 + k * (WINDOW_AHEAD - 90.0) / maxf(n_same, 1), 90.0 + (k + 1) * (WINDOW_AHEAD - 90.0) / maxf(n_same, 1))
		_spawn_same(s if s >= 0.0 else _player_s + WINDOW_AHEAD * 3.0)
	# Oncoming: a path = the route backwards; u = length - s.
	_paths.append({"pts": PackedVector3Array(), "cum": PackedFloat32Array(), "total": track.length,
		"width": 8.0, "lanes": 2, "elevated": false, "hide": PackedByteArray()})
	for k in n_oncoming:
		var s := _spot(40.0 + k * WINDOW_AHEAD / maxf(n_oncoming, 1), 40.0 + (k + 1) * WINDOW_AHEAD / maxf(n_oncoming, 1))
		_spawn_oncoming_at(s if s >= 0.0 else _player_s + WINDOW_AHEAD * 3.0)
	print("[traffic] corridor: %d same way, %d oncoming in %.0f ms" % [vehicles.size(), oncoming.size(), (Time.get_ticks_usec() - t0) / 1000.0])


func _weighted() -> Array:
	var out := []
	for k: String in FLEET:
		for _w in int(FLEET[k]):
			out.append(k)
	return out


# --------------------------------------------------------------------------------------
# lanes: right half of the road for the race direction
# --------------------------------------------------------------------------------------

func _road_hw(i: int) -> float:
	var r: Variant = track.get("road_hw")
	if r is PackedFloat32Array and i < (r as PackedFloat32Array).size():
		return (r as PackedFloat32Array)[i]
	return float(track.half_w[i])


func _lanes_total(i: int) -> int:
	return 2 if _road_hw(i) >= 6.2 else 1    # lanes per direction


func _lanes_used(i: int) -> int:
	return _lanes_total(i)


func _lane_lat(i: int, lane: int, kind: String) -> float:
	var hw := _road_hw(i)
	var n := _lanes_total(i)
	var lw := (hw - 0.4) / n
	var lat := 0.4 + (clampi(lane, 0, n - 1) + 0.5) * lw
	var half: float = float(KINDS[kind]["w"]) * 0.5
	return clampf(lat, half + 0.15, maxf(hw - half - 0.2, half + 0.2))


# --------------------------------------------------------------------------------------
# spawning / recycling
# --------------------------------------------------------------------------------------

func _spawn_same(s: float) -> void:
	var kind: String = _pick()
	var i := _idx_at(s)
	_spawn(kind, s, 0, _lane_lat(i, 0, kind))
	var v: Dictionary = vehicles[vehicles.size() - 1]
	_dress(v["model"], kind)
	(v["body"] as Node).set_meta("traffic", self)


func _spawn_oncoming_at(s: float) -> void:
	var kind: String = _pick()
	var spec: Dictionary = KINDS[kind]
	var mdl := _make_model(kind)
	_dress(mdl, kind)
	var body := AnimatableBody3D.new()
	body.name = "Oncoming_%s_%d" % [kind, oncoming.size()]
	body.sync_to_physics = true
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(spec["w"], float(spec["h"]) - 0.3, spec["len"])
	cs.shape = bs
	cs.position = Vector3(0, float(spec["h"]) * 0.5 + 0.15, 0)
	body.add_child(cs)
	add_child(body)
	var model: Node3D = mdl["node"]
	model.rotation.y = PI
	model.position.z = float(spec["cz"])
	body.add_child(model)
	var vr: Array = spec["v"]
	var cruise := _rng.randf_range(vr[0], vr[1])
	body.set_meta("traffic", self)
	oncoming.append({"node": body, "kind": kind, "path": 0, "u": track.length - s, "lane": 1,
		"v": cruise, "cruise": cruise, "len": spec["len"], "r": spec["r"], "model": mdl, "brake": false})


## Shown and solid, or hidden with its collider off (no free spot in the window).
func _park(n: Node3D, on: bool) -> void:
	if n.visible == on:
		return
	n.visible = on
	for c in n.get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).set_deferred("disabled", not on)


func _pick() -> String:
	var kinds := _weighted()
	return kinds[_rng.randi() % kinds.size()]


## Italian bus boards instead of the Shinkai destinations.
func _dress(mdl: Dictionary, kind: String) -> void:
	if kind != "bus":
		return
	for l in (mdl["node"] as Node).find_children("*", "Label3D", true, false):
		var lb := l as Label3D
		if lb.text.unicode_at(0) > 255 or lb.font == JP_FONT:
			lb.text = BOARDS[_rng.randi() % BOARDS.size()]
			lb.font = LATIN_FONT


func _ds(s: float) -> float:
	var d := s - _player_s
	if _closed:
		d = fposmod(d, track.length)
		if d > track.length * 0.5:
			d -= track.length
	return d


## Where traffic may be: avenues and the Statale, not the narrow town streets, not on the
## grid (first START_FREE m of a sprint) nor in the last metres before the finish.
const START_FREE := 320.0

func _allowed(s: float) -> bool:
	if not _closed and (s < START_FREE or s > track.length - 60.0):
		return false
	return str(track.zones[_idx_at(s)]) != "street" and str(track.zones[_idx_at(s + 25.0)]) != "street" \
		and str(track.zones[_idx_at(s - 25.0)]) != "street"


## A free, allowed spot in [a, b] metres ahead of the player (-1 when none).
func _spot(a: float, b: float) -> float:
	for _t in 10:
		var s := _player_s + _rng.randf_range(a, b)
		if not _closed and s > track.length - 40.0:
			return -1.0
		if _closed:
			s = fposmod(s, track.length)
		if _allowed(s) and not _too_close(s, 0.0, 24.0) and _clear_of_racers(s):
			return s
	return -1.0


func _clear_of_racers(s: float) -> bool:
	var p := _xf_at(s, 0.0).origin
	for r in _racers:
		if (r["pos"] as Vector3).distance_to(p) < 45.0:
			return false
	return true


func _edge_s() -> float:
	return _spot(WINDOW_AHEAD * 0.75, WINDOW_AHEAD)


func _physics_process(delta: float) -> void:
	if track == null:
		return
	var ps: Variant = race.get("progress") if race else null
	if ps is Array and not (ps as Array).is_empty():
		_player_s = float(track.dists[int(ps[0]["idx"])])
	super._physics_process(delta)
	_update_wrecks(delta)
	_recycle()


func _recycle() -> void:
	for v in vehicles:
		var d := _ds(float(v["s"]))
		var out: bool = d < -WINDOW_BEHIND or d > WINDOW_AHEAD + 120.0 or (not _closed and float(v["s"]) > track.length - 15.0) \
			or (not _allowed(float(v["s"])) and d > 60.0)
		if out and not v["knocked"] and v.get("wreck") == null:
			var s := _edge_s()
			if s < 0.0:
				_park(v["body"], false)
				v["v"] = 0.0
				continue
			var i := _idx_at(s)
			v["s"] = s
			v["lane"] = _rng.randi_range(0, _lanes_used(i) - 1)
			v["lat"] = _lane_lat(i, int(v["lane"]), v["kind"])
			v["tlat"] = v["lat"]
			v["lat_v"] = 0.0
			v["v"] = float(v["cruise"]) * 0.8
			v["stop_t"] = 0.0
			v["yaw"] = 0.0
			_park(v["body"], true)
	for o in oncoming:
		if o.get("wreck") != null:
			continue
		var s: float = float(track.length) - float(o["u"])
		var d := _ds(s)
		if d < -WINDOW_BEHIND or d > WINDOW_AHEAD + 150.0 or (not _allowed(s) and d > 60.0):
			var ns := _edge_s()
			if ns < 0.0:
				_park(o["node"], false)
				continue
			o["u"] = track.length - ns
			o["v"] = o["cruise"]
			_park(o["node"], true)


## Oncoming: drive the race route backwards in the left half of the road.
func _drive_oncoming(o: Dictionary, dt: float) -> void:
	if o.get("wreck") != null:
		return
	var L: float = track.length
	var gap := 999.0
	var lead_v: float = o["cruise"]
	for q in oncoming:
		if q == o:
			continue
		var ds := float(q["u"]) - float(o["u"])
		if _closed:
			ds = fposmod(ds, L)
		if ds > 0.01 and ds < 80.0:
			var g := ds - (float(q["len"]) + float(o["len"])) * 0.5
			if g < gap:
				gap = g
				lead_v = q["v"]
	var s := L - float(o["u"])
	var my_lat := -_lane_lat(_idx_at(s), 0, str(o["kind"]))
	for r in _racers:
		var ds := s - float(r["s"])          # racer ahead of me = smaller s on the route
		if _closed:
			ds = fposmod(ds, L)
		if ds > 0.0 and ds < 60.0 and absf(float(r["lat"]) - my_lat) < 2.6:
			var g := ds - float(o["len"]) * 0.5 - 2.4
			if g < gap:
				gap = g
				lead_v = 0.0
	var i := _idx_at(s)
	var v0: float = o["cruise"]
	match str(track.zones[i]):
		"highway":
			v0 *= 1.4
		"street":
			v0 *= 0.85
	var ka := absf(float(track.curv[_idx_at(s - 20.0)]))
	if ka > 0.001:
		v0 = minf(v0, sqrt(2.6 / ka))
	var cv: float = o["v"]
	var dv := cv - lead_v
	var s_star := 2.0 + maxf(0.0, cv * 1.2 + cv * dv / (2.0 * sqrt(1.3 * 2.4)))
	var acc := clampf(1.3 * (1.0 - pow(cv / maxf(v0, 0.5), 4.0) - pow(s_star / maxf(gap, 0.1), 2.0)), -8.0, 1.3)
	cv = clampf(cv + acc * dt, 0.0, 40.0)
	o["v"] = cv
	o["u"] = float(o["u"]) + cv * dt
	if _closed:
		o["u"] = fposmod(float(o["u"]), L)
	s = L - float(o["u"])
	var kind: String = o["kind"]
	var lat := -_lane_lat(_idx_at(s), 0, kind)
	var xf := _xf_at(s, lat)
	xf.basis = xf.basis * Basis(Vector3.UP, PI)     # facing back along the route
	var node: Node3D = o["node"]
	node.global_transform = xf
	var mdl: Dictionary = o["model"]
	var spin := cv / float(o["r"]) * dt
	for wm in mdl["wheels"]:
		var wn := wm as Node3D
		wn.rotation.x = wrapf(wn.rotation.x + spin, -PI, PI)
	var brake_now := acc < -0.7
	if brake_now != bool(o["brake"]):
		o["brake"] = brake_now
		var bmi: MeshInstance3D = mdl["body"]
		if bmi:
			bmi.set_instance_shader_parameter("brake", 1.0 if brake_now else 0.0)


## Point to point: no wrap-around (a vehicle past the finish is recycled, not teleported).
func _idx_at(s: float) -> int:
	var m: int = track.pts.size()
	if _closed:
		return posmod(int(fposmod(s, track.length) / float(track.STEP)), m)
	return clampi(int(s / float(track.STEP)), 0, m - 1)


func _xf_at(s: float, lat: float) -> Transform3D:
	if _closed:
		return super._xf_at(s, lat)
	var m: int = track.pts.size()
	var f: float = clampf(s / float(track.STEP), 0.0, m - 1.001)
	var i0 := int(f)
	var i1 := mini(i0 + 1, m - 1)
	var t: float = f - floorf(f)
	var p: Vector3 = (track.pts[i0] as Vector3).lerp(track.pts[i1], t)
	var r: Vector3 = (track.rights[i0] as Vector3).lerp(track.rights[i1], t).normalized()
	var fwd: Vector3 = (track.tans[i0] as Vector3).lerp(track.tans[i1], t).normalized()
	var up := r.cross(fwd).normalized()
	if up.y < 0.0:
		up = -up
	return Transform3D(Basis.looking_at(fwd, up), p + r * lat)


## Same-direction vehicles (base) plus the oncoming ones, which the AI must dodge too: they
## come back with a negative speed so a racer behind one brakes or passes on the right.
func nearby(s: float, ahead: float) -> Array:
	var out := super.nearby(s, ahead)
	var L: float = track.length
	for o in oncoming:
		if not (o["node"] as Node3D).visible:
			continue
		var os := L - float(o["u"])
		var ds := os - s
		if _closed:
			ds = fposmod(ds, L)
			if ds > L * 0.5:
				ds -= L
		if ds > -(float(o["len"]) * 0.5 + 4.0) and ds <= ahead:
			var lat := -_lane_lat(_idx_at(os), 0, str(o["kind"]))
			out.append({"ds": ds, "lat": lat, "tlat": lat, "v": -float(o["v"]),
				"half_w": float(KINDS[o["kind"]]["w"]) * 0.5, "len": o["len"]})
	return out


# --------------------------------------------------------------------------------------
# Crashes
# --------------------------------------------------------------------------------------

## Wrecks are skipped by the kinematic driving; their dict follows the wreck (s / u, speed 0)
## so the vehicles behind brake for it, and one that still touches it joins the crash.
func _drive(v: Dictionary, dt: float) -> void:
	if v.get("wreck") == null:
		super._drive(v, dt)


func _apply(v: Dictionary, dt: float) -> void:
	if v.get("wreck") == null:
		super._apply(v, dt)


## Racer contact is physical now (crash), not the scripted knock of the base class.
func _check_hits(_v: Dictionary) -> void:
	pass


func _ghost_s() -> float:
	return fposmod(_player_s + track.length * 0.5, track.length) if _closed else -10000.0


## A racer touched traffic body `tb` (car.gd, deferred): swap the kinematic vehicle for a
## rigid body with its mass and velocity; the physics engine does the rest.
func crash(tb: Node, car: RigidBody3D, car_vel: Vector3) -> void:
	if not is_instance_valid(tb) or not is_instance_valid(car):
		return
	var d: Dictionary = {}
	var same := true
	for v in vehicles:
		if v["body"] == tb:
			d = v
	if d.is_empty():
		same = false
		for o in oncoming:
			if o["node"] == tb:
				d = o
	if d.is_empty() or d.get("wreck") != null:
		return
	var body := tb as Node3D
	var kind: String = d["kind"]
	var spec: Dictionary = KINDS[kind]
	var vel := -body.global_basis.z * float(d["v"])
	var rb := RigidBody3D.new()
	rb.name = "Wreck_" + str(body.name)
	rb.mass = float(spec["mass"])
	rb.collision_layer = 1
	rb.collision_mask = 1
	rb.linear_damp = 0.12
	rb.angular_damp = 0.8
	rb.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	rb.center_of_mass = Vector3(0, float(spec["h"]) * 0.33, 0)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.85
	pm.bounce = 0.12
	rb.physics_material_override = pm
	for c in body.get_children():
		if c is CollisionShape3D:
			var cs := CollisionShape3D.new()
			cs.shape = (c as CollisionShape3D).shape
			cs.position = (c as CollisionShape3D).position
			rb.add_child(cs)
	add_child(rb)
	rb.global_transform = body.global_transform
	var mdl: Dictionary = d["model"]
	var model: Node3D = mdl["node"]
	d["model_xf"] = model.transform
	model.reparent(rb, true)
	_park(body, false)
	# Closing speed decides how hard it goes: a little lift and spin past ~40 km/h, never a rocket.
	var sev := (car_vel - vel).length()
	var lift := clampf((sev - 11.0) * 0.12, 0.0, 2.6)
	var side := body.global_basis.x.dot((car_vel - vel).normalized() if sev > 0.1 else Vector3.ZERO)
	rb.linear_velocity = vel + Vector3.UP * lift
	rb.angular_velocity = Vector3.UP * clampf(side * sev * 0.06 + _rng.randf_range(-0.3, 0.3), -2.5, 2.5) \
		+ body.global_basis.z * clampf(side * lift * 0.25, -0.8, 0.8)
	if sev > 15.0:
		car.apply_central_impulse(Vector3.UP * car.mass * clampf((sev - 15.0) * 0.06, 0.0, 1.2))
	d["wreck"] = rb
	d["wreck_t"] = 0.0
	d["wreck_still"] = 0.0
	d["hazard"] = true
	if same:
		d["knocked"] = false
		stats["knocks"] += 1
		_maybe_honk(d, 0.8)


func _update_wrecks(dt: float) -> void:
	for v in vehicles:
		if v.get("wreck") != null:
			_wreck_tick(v, dt, true)
	for o in oncoming:
		if o.get("wreck") != null:
			_wreck_tick(o, dt, false)


func _wreck_tick(d: Dictionary, dt: float, same: bool) -> void:
	var rb: RigidBody3D = d["wreck"]
	d["wreck_t"] = float(d["wreck_t"]) + dt
	var p := rb.global_position
	var i: int = track.nearest_sample(p)
	var off: Vector3 = p - track.pts[i]
	var ws := float(track.dists[i]) + off.dot(track.tans[i])
	if _closed:
		ws = fposmod(ws, track.length)
	d["v"] = 0.0
	if same:
		d["s"] = ws
		d["lat"] = off.dot(track.rights[i])
		d["lane"] = _nearest_lane(i, float(d["lat"]), d["kind"])
	else:
		d["u"] = track.length - ws
	_chain(rb, d)
	var still := rb.linear_velocity.length() < 0.7 and rb.angular_velocity.length() < 0.5
	d["wreck_still"] = float(d["wreck_still"]) + dt if still else 0.0
	var behind := _ds(ws) < -WINDOW_BEHIND or _ds(ws) > WINDOW_AHEAD + 200.0 or p.y < -500.0
	if same and float(d["wreck_still"]) > 1.2 and rb.global_basis.y.y > 0.85:
		var lat := off.dot(track.rights[i])
		var wf := -rb.global_basis.z
		var yaw := atan2(-wf.dot(track.rights[i]), wf.dot(track.tans[i]))
		if OS.has_environment("WRECK_LOG") and int(d["wreck_t"] * 2.0) != int((d["wreck_t"] - dt) * 2.0):
			print("[wreck] lat=%.1f road_hw=%.1f yaw=%.2f" % [lat, track.road_hw[i], yaw])
		if absf(lat) < float(track.road_hw[i]) + 0.5 and absf(yaw) < 1.7:
			_end_wreck(d, same)
			d["s"] = ws
			d["lat"] = lat
			d["tlat"] = lat
			d["lat_v"] = 0.0
			d["k_lat_v"] = 0.0
			d["yaw"] = yaw
			d["yaw_v"] = 0.0
			d["v"] = 0.0
			d["stop_t"] = _rng.randf_range(2.5, 4.0)
			d["cool"] = 1.5
			d["lane"] = _nearest_lane(i, lat, d["kind"])
			_park(d["body"], true)
			super._apply(d, 0.0)
			return
	if behind or float(d["wreck_t"]) > 45.0:
		_end_wreck(d, same)
		if same:
			d["s"] = _ghost_s()      # out of the window: _recycle puts it back at the edge
		else:
			d["u"] = track.length - _ghost_s() if _closed else track.length + 10000.0


## A kinematic vehicle running into a wreck crashes too (pile-up) instead of shoving it.
func _chain(rb: RigidBody3D, wd: Dictionary) -> void:
	var p := rb.global_position
	var r0 := float(wd["len"]) * 0.5
	for list: Array in [vehicles, oncoming]:
		for d in list:
			if d == wd or d.get("wreck") != null:
				continue
			var b: Node3D = d["body"] if d.has("body") else d["node"]
			if not b.visible:
				continue
			var reach := r0 + float(d["len"]) * 0.5 + 0.4
			var q := b.global_position
			if absf(q.y - p.y) > 3.0 or Vector2(q.x - p.x, q.z - p.z).length() > reach:
				continue
			# Close enough: test the vehicle's box against the wreck's centre line.
			var lp := b.global_transform.affine_inverse() * p
			var hw := (float(d["half_w"]) if d.has("half_w") else float(KINDS[d["kind"]]["w"]) * 0.5) + 1.1
			if absf(lp.x) < hw and absf(lp.z) < reach:
				crash(b, rb, rb.linear_velocity)


func _end_wreck(d: Dictionary, same: bool) -> void:
	var rb: RigidBody3D = d["wreck"]
	var mdl: Dictionary = d["model"]
	var model: Node3D = mdl["node"]
	var body: Node3D = d["body"] if same else d["node"]
	model.reparent(body, false)
	model.transform = d["model_xf"]
	rb.queue_free()
	d["wreck"] = null
	d["hazard"] = false
