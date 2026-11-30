extends Node
## AI opponent: follows the track's racing line with a lateral lane offset (overtakes),
## target speed from the line's speed profile x skill, pure-pursuit steering, brakes on
## speed error, light rubber-banding to the player so races stay close, uses nitro on
## straights. Unsticks itself if wedged against a wall.
## Civilian traffic (track.traffic, scripts/world/traffic.gd): looks ahead along its path,
## picks the free side to pass a slower vehicle (queues at red lights included; uses both the
## vehicle's lane and the lane it is moving into), or follows it if boxed in. Keeps inside
## the drivable width (track.usable_l / usable_r: lane closures at road works).

var car: RigidBody3D
var track: Node3D
var skill := 0.9            ## 0.75 .. 1.0 multiplier on corner speeds
var lane := 0.0             ## preferred lateral offset (m)
var player: RigidBody3D
var player_progress := 0.0
var my_progress := 0.0
var enabled := true

var _idx := 0
var _stuck_t := 0.0
var _reverse_t := 0.0
var _lane_t := 0.0
var _dodge_lat := 0.0       ## absolute lateral target (m from centre) while passing traffic
var _dodge_t := 0.0
var _traffic_cap := 999.0   ## speed cap when boxed in behind traffic
var _prog_idx := -1         ## no-progress watchdog (wedged against traffic / walls)
var _prog_t := 0.0


func _physics_process(delta: float) -> void:
	if car == null or track == null or not enabled:
		return
	var pts: PackedVector3Array = track.racing_line
	var spd: PackedFloat32Array = track.line_speed
	var m := pts.size()
	_idx = track.nearest_sample(car.global_position, _idx, 30)
	var v: float = car.linear_velocity.length()
	# Lane drift: change lane slowly, dodge cars ahead.
	_lane_t -= delta
	if _lane_t <= 0.0:
		_lane_t = randf_range(3.0, 7.0)
		lane = clampf(lane + randf_range(-2.0, 2.0), -2.5, 2.5)
	_avoid_traffic(v, delta)
	var look := int(clampf(6.0 + v * 0.45, 6.0, 30.0) / track.STEP)
	var ti := _ix(_idx + look, m)
	var centre: Vector3 = track.pts[ti]
	var right: Vector3 = track.rights[ti]
	var line_lat: float = (pts[ti] - centre).dot(right)
	var want_lat: float = line_lat + lane
	if _dodge_t > 0.0:
		want_lat = _dodge_lat
	want_lat = clampf(want_lat, -(_usable(track.get("usable_l"), ti) - 1.3), _usable(track.get("usable_r"), ti) - 1.3)
	var target: Vector3 = pts[ti] + right * (want_lat - line_lat)
	var to: Vector3 = target - car.global_position
	var fwd: Vector3 = -car.global_basis.z
	var cright: Vector3 = car.global_basis.x
	var ang: float = atan2(to.dot(cright), to.dot(fwd))
	car.steer = clampf(ang * 2.4, -1.0, 1.0)
	# Speed target: look ahead for the slowest point within braking distance.
	var target_v := 999.0
	var ahead := int(clampf(v * v / 18.0 + 10.0, 10.0, 160.0) / track.STEP)
	for k in range(0, ahead, 2):
		target_v = minf(target_v, spd[_ix(_idx + k, m)] * skill)
	# Rubber band.
	var gap := player_progress - my_progress
	var band := clampf(gap / 250.0, -0.12, 0.18)
	target_v *= 1.0 + band
	target_v = minf(target_v, _traffic_cap)
	var err := target_v - v
	if err > 0.5:
		car.throttle = clampf(err / 6.0, 0.35, 1.0)
		car.brake = 0.0
	elif err < -2.0:
		car.throttle = 0.0
		car.brake = clampf(-err / 10.0, 0.2, 1.0)
	else:
		car.throttle = 0.25
		car.brake = 0.0
	car.handbrake = false
	car.nitro = absf(ang) < 0.05 and err > 15.0 and car.nos > 0.2 and gap > -60.0 and _traffic_cap > 900.0
	_watchdog(delta)
	# Stuck recovery.
	if v < 2.0 and car.throttle > 0.3:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	if _stuck_t > 1.5:
		_reverse_t = 1.2
		_stuck_t = 0.0
	if _reverse_t > 0.0:
		_reverse_t -= delta
		car.throttle = 0.0
		car.brake = 1.0
		car.steer = -car.steer


func _usable(arr: Variant, i: int) -> float:
	if arr is PackedFloat32Array and (arr as PackedFloat32Array).size() > i:
		return (arr as PackedFloat32Array)[i]
	return float(track.half_w[i])


## Traffic look-ahead: find the nearest civilian vehicle that sits on our intended path
## and choose a free side to pass it; if both sides are blocked, cap speed behind it.
func _avoid_traffic(v: float, delta: float) -> void:
	_dodge_t -= delta
	_traffic_cap = 999.0
	var tr: Variant = track.get("traffic")
	if tr == null or not is_instance_valid(tr):
		return
	var m: int = track.pts.size()
	var s: float = track.dists[_idx]
	var my_lat: float = (car.global_position - track.pts[_idx]).dot(track.rights[_idx])
	var look := clampf(v * 2.6 + 20.0, 25.0, 110.0)
	var raw: Array = tr.nearby(s, look * 2.0)
	if raw.is_empty():
		return
	# Oncoming vehicles (v < 0) are judged where we will meet them, not where they are now.
	var list: Array = []
	for o0: Dictionary in raw:
		var o := o0.duplicate()
		var ov: float = o["v"]
		if ov < 0.0:
			o["ds"] = float(o["ds"]) * maxf(v, 1.0) / (maxf(v, 1.0) - ov)
			o["v"] = 0.0
			o["oncoming"] = true
		if float(o["ds"]) <= look:
			list.append(o)
	if list.is_empty():
		return
	var block: Dictionary = {}
	var bd := INF
	var intended := 0.0
	for o in list:
		var ods: float = o["ds"]
		var oi := _ix(_idx + int(maxf(ods, 0.0) / track.STEP), m)
		var tgt: float = _dodge_lat if _dodge_t > 0.0 else (track.racing_line[oi] - track.pts[oi]).dot(track.rights[oi]) + lane
		var conv := clampf(ods / (v + 10.0), 0.0, 1.0)      # ~1 s to converge onto the intended line
		var path_lat := lerpf(my_lat, tgt, conv)
		var clear: float = float(o["half_w"]) + 1.75
		var closing: bool = v > float(o["v"]) - 0.5 or ods < float(o["len"]) * 0.5 + 3.0 or o.has("oncoming")
		# a vehicle changing lanes blocks both where it is and where it is going
		var olat: float = float(o["lat"])
		var otl: float = float(o.get("tlat", olat))
		var dlat := minf(absf(olat - path_lat), absf(lerpf(olat, otl, clampf(ods / (v + 5.0), 0.0, 1.0)) - path_lat))
		if dlat < clear and ods < bd and closing:
			block = o
			bd = ods
			intended = tgt
	if block.is_empty():
		return
	var ui := _ix(_idx + int(bd / track.STEP), m)
	var lo := -(_usable(track.get("usable_l"), ui) - 1.4)
	var hi := _usable(track.get("usable_r"), ui) - 1.4
	var best_lat := 0.0
	var best_cost := INF
	for side: float in [-1.0, 1.0]:
		var bl: float = float(block["lat"])
		var btl: float = float(block.get("tlat", bl))
		var edge: float = maxf(bl, btl) if side > 0.0 else minf(bl, btl)
		var cand: float = edge + side * (float(block["half_w"]) + 2.4)
		if cand < lo or cand > hi:
			continue
		var ok := true
		for o in list:
			if o == block:
				continue
			var near_lat := minf(absf(float(o["lat"]) - cand), absf(float(o.get("tlat", o["lat"])) - cand))
			if absf(float(o["ds"]) - bd) < float(o["len"]) * 0.5 + 12.0 and near_lat < float(o["half_w"]) + 1.7:
				ok = false
				break
		if not ok:
			continue
		var cost := absf(cand - intended) + absf(cand - my_lat) * 0.5
		if cost < best_cost:
			best_cost = cost
			best_lat = cand
	var can_pass := best_cost < INF
	if can_pass:
		_dodge_lat = best_lat
		_dodge_t = 0.9
	elif block.has("oncoming"):
		_traffic_cap = 6.0 + maxf(bd - 10.0, 0.0) * 0.5   # nowhere to go: slow, it passes in a moment
	else:
		_traffic_cap = float(block["v"]) + maxf(bd - 14.0, 0.0) * 0.3
	# still lined up with it and less than a second away: scrub speed while swerving
	# (keep a crawl when a side is free so the car can steer round a stopped vehicle)
	if bd > 0.0 and bd < v * 0.9 + 6.0 and absf(float(block["lat"]) - my_lat) < float(block["half_w"]) + 1.3:
		var cap := float(block["v"]) + maxf(bd - 8.0, 0.0) * 0.5
		if can_pass:
			cap = maxf(cap, 3.5)
		_traffic_cap = minf(_traffic_cap, cap)


## If the car hasn't advanced for a while (wedged against a vehicle or a wall), put it
## back on the racing line a little further on.
func _watchdog(delta: float) -> void:
	var m: int = track.pts.size()
	if _prog_idx < 0 or posmod(_idx - _prog_idx, m) >= 4 and posmod(_idx - _prog_idx, m) < m / 2:
		_prog_idx = _idx
		_prog_t = 0.0
		return
	_prog_t += delta
	if _prog_t < (4.0 if track.has_method("finish_index") else 9.0):
		return
	var i := _ix(_idx + 6, m)
	if OS.get_cmdline_user_args().has("--telemetry"):
		print("[ai] watchdog reset %s at idx %d (%.0f, %.0f)" % [car.name, _idx, car.global_position.x, car.global_position.z])
	var p: Vector3 = track.racing_line[i] + Vector3.UP * 0.6
	car.reset_to(Transform3D(Basis.looking_at(track.tans[i], Vector3.UP), p))
	_prog_idx = i
	_prog_t = 0.0
	_reverse_t = 0.0
	_stuck_t = 0.0


## Sample index ahead: wraps on a closed circuit, stops at the finish on a point-to-point route.
func _ix(i: int, m: int) -> int:
	if bool(track.layout.get("closed", true)):
		return posmod(i, m)
	return clampi(i, 0, m - 1)
