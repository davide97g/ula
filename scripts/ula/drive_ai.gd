extends Node
## Drives a car.gd car on Le Alte's real road network (OpenWorld.next_leg): keeps right,
## slows for bends, brakes for whatever is in front (cars, people), picks turns at random.
## mode "cruise" = traffic; "pursue" = police: turns toward `target`, faster, rams it when close.
## Child of the car; removed when the player takes the car.

var car: RigidBody3D
var ow: Node3D                  ## OpenWorld
var mode := "cruise"
var target: Node3D              ## pursue
var cruise := 13.0              ## m/s on a residential street, scaled by road rank
var aggressive := false
var stuck_t := 0.0
var stopped := false            ## held (e.g. red light, scared driver)

var _rng := RandomNumberGenerator.new()
var _path := PackedVector2Array()
var _leg: Array = []            ## [road, index, dir] being appended
var _space: PhysicsDirectSpaceState3D
var _reverse_t := 0.0
var _honk_t := 0.0


func _ready() -> void:
	_rng.randomize()


func start_on(road, i: int, dir: int) -> void:
	_path.clear()
	_leg = [road, i, dir]
	_extend(80.0)


func _lane_off(road) -> float:
	if road.oneway:
		return 0.0
	return clampf(road.width * 0.25, 1.3, 2.6)


func _extend(min_len: float) -> void:
	var guard := 0
	while _path_len() < min_len and guard < 12 and not _leg.is_empty():
		guard += 1
		var r = _leg[0]
		var i: int = _leg[1]
		var d: int = _leg[2]
		if r.dead:
			_leg = []
			return
		var off := _lane_off(r)
		var j := i
		while j >= 0 and j < r.pts.size():
			var a: Vector2 = r.pts[clampi(j - d, 0, r.pts.size() - 1)]
			var b: Vector2 = r.pts[clampi(j + d, 0, r.pts.size() - 1)]
			var t := (b - a).normalized() if a != b else Vector2.RIGHT
			var p: Vector2 = r.pts[j] + Vector2(-t.y, t.x) * off
			if _path.is_empty() or _path[_path.size() - 1].distance_to(p) > 1.5:
				_path.append(p)
			j += d
		var bias := Vector2.ZERO
		if mode == "pursue" and is_instance_valid(target):
			var end: Vector2 = r.pts[r.pts.size() - 1 if d > 0 else 0]
			bias = (Vector2(target.global_position.x, target.global_position.z) - end).normalized()
		var nx: Array = ow.next_leg(r, d, _rng, bias)
		if nx.is_empty():
			# dead end: turn around on the same road
			_leg = [r, r.pts.size() - 1 if d < 0 else 0, -d]
		else:
			_leg = nx


func _path_len() -> float:
	var s := 0.0
	for k in range(1, _path.size()):
		s += _path[k].distance_to(_path[k - 1])
	return s


func _physics_process(delta: float) -> void:
	if car == null or not is_instance_valid(car) or ow == null:
		return
	var pos := car.global_position
	var p2 := Vector2(pos.x, pos.z)
	var v := car.linear_velocity.length()
	# consume passed points
	while _path.size() > 2 and _path[0].distance_to(p2) < maxf(5.0, v * 0.35):
		_path.remove_at(0)
	if _path.size() > 2 and _path[1].distance_to(p2) < _path[0].distance_to(p2):
		_path.remove_at(0)
	if _path_len() < 60.0:
		_extend(110.0)
	if _path.size() < 2:
		car.throttle = 0.0
		car.brake = 1.0
		return
	if mode == "pursue" and is_instance_valid(target):
		var tp := target.global_position
		var dt := Vector2(tp.x, tp.z).distance_to(p2)
		if dt < 40.0:
			_drive_to(Vector2(tp.x, tp.z), 26.0, delta, true)
			return
		if _rng.randf() < delta * 0.5:   # re-plan toward the target now and then
			var near: Array = ow.nearest_road(pos)
			if not near.is_empty():
				var r = near[0]
				var i: int = near[1]
				var fwd := -car.global_basis.z
				var d := 1
				if i + 1 < r.pts.size():
					var seg: Vector2 = r.pts[i + 1] - r.pts[i]
					d = 1 if seg.dot(Vector2(fwd.x, fwd.z)) >= 0.0 else -1
				if r.oneway:
					d = 1
				_path.clear()
				_leg = [r, i, d]
				_extend(110.0)
	# lookahead point
	var look := 6.0 + v * 0.55
	var tgt := _point_along(p2, look)
	# speed from the bend ahead
	var far := _point_along(p2, 14.0 + v * 1.4)
	var d1 := (tgt - p2).normalized()
	var d2 := (far - tgt).normalized()
	var bend := 1.0 - clampf(d1.dot(d2), -1.0, 1.0)
	var vmax := cruise * (1.0 if mode == "cruise" else 2.1)
	if not _leg.is_empty():
		vmax *= 0.85 + 0.12 * float(_leg[0].rank)
	vmax = minf(vmax, lerpf(vmax, 5.0, clampf(bend * 2.2, 0.0, 1.0)))
	_drive_to(tgt, vmax, delta, false)


func _point_along(p2: Vector2, dist: float) -> Vector2:
	var acc := 0.0
	var prev := p2
	for k in _path.size():
		var q := _path[k]
		var seg := prev.distance_to(q)
		if acc + seg >= dist and seg > 0.001:
			return prev.lerp(q, (dist - acc) / seg)
		acc += seg
		prev = q
	return _path[_path.size() - 1]


func _drive_to(tgt: Vector2, vmax: float, delta: float, ram: bool) -> void:
	var xf := car.global_transform
	var local := xf.basis.inverse() * (Vector3(tgt.x, xf.origin.y, tgt.y) - xf.origin)
	var ang := atan2(local.x, -local.z)
	var v: float = car.forward_speed
	# obstacle ahead
	var block := _obstacle_ahead(maxf(7.0, absf(v) * 1.3))
	var want := vmax
	if stopped:
		want = 0.0
	if block > 0.0 and not ram:
		want = minf(want, maxf(0.0, (block - 5.0) * 0.8))
		if block < 9.0 and v < 1.0:
			_honk_t += delta
	# stuck: back up a bit
	if absf(v) < 0.6 and want > 2.0:
		stuck_t += delta
	else:
		stuck_t = maxf(stuck_t - delta, 0.0)
	if stuck_t > 2.5:
		_reverse_t = 1.4
		stuck_t = 0.0
	if _reverse_t > 0.0:
		_reverse_t -= delta
		car.steer = clampf(-ang * 2.0, -1.0, 1.0)
		car.throttle = 0.0
		car.brake = 0.7
		car.handbrake = false
		return
	car.steer = clampf(ang * 2.2, -1.0, 1.0)
	if absf(ang) > 1.6 and v < 3.0:
		car.steer = signf(ang)
	var err: float = want - v
	if err > 0.5:
		car.throttle = clampf(err * 0.25, 0.15, 1.0 if mode == "pursue" else 0.65)
		car.brake = 0.0
	elif err < -1.0:
		car.throttle = 0.0
		car.brake = clampf(-err * 0.18, 0.1, 1.0)
	else:
		car.throttle = 0.12
		car.brake = 0.0
	if want < 0.5 and v < 1.5:
		car.throttle = 0.0
		car.brake = 1.0
	car.handbrake = false
	car.nitro = false


## Distance to the nearest body in a narrow box ahead (0 = clear).
func _obstacle_ahead(dist: float) -> float:
	if _space == null:
		_space = car.get_world_3d().direct_space_state
	var xf := car.global_transform
	var fwd := -xf.basis.z
	var from := xf.origin + Vector3.UP * 0.8 + fwd * 2.4
	var best := 0.0
	for side in [-0.6, 0.6]:
		var o: Vector3 = from + xf.basis.x * side
		var q := PhysicsRayQueryParameters3D.create(o, o + fwd * dist + xf.basis.x * car.steer * 1.5, 2 | 4)
		q.exclude = [car.get_rid()]
		var hit := _space.intersect_ray(q)
		if not hit.is_empty():
			var d: float = o.distance_to(hit.position)
			best = d if best == 0.0 else minf(best, d)
	return best
