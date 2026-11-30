extends Node
## Drift scoring (arcade, tuner-era style): points flow while the car is sliding, scaled by
## angle and speed; style bonuses stack on top (wall proximity, extreme angle, high speed,
## long drift, side-to-side link). Drifts linked within the grace window grow a multiplier
## (x1..x10). The chain is BANKED when the grace runs out with the car straight; it is LOST
## on a wall hit, a spin, or crawling. Events: drift / free drift / also shown in races.
##
## Owner calls setup(car, hud) then update(delta) every physics tick while racing.
## Reads: car.drifting, car.drift_angle, car.speed_kmh, car.grounded_count, car.hit_wall.

const Sfx := preload("res://scripts/audio/sfx.gd")

signal banked(points: int)
signal lost(points: int, reason: String)

const GRACE := 1.6               ## s without drifting before the chain banks
const MIN_DEG := 12.0
const MIN_KMH := 32.0
const MAX_MULT := 10
const WALL_RANGE := 2.6          ## m from the body side/rear to a wall for the bonus

var car: RigidBody3D
var hud: CanvasLayer
var total := 0                   ## banked score
var chain := 0.0                 ## raw points of the current chain (before multiplier)
var mult := 1
var best_chain := 0
var active := true

var _grace := 0.0
var _seg_t := 0.0                ## current drift segment duration
var _seg_side := 0.0
var _was_drifting := false
var _long_awarded := 0
var _tags := {}                  ## tag -> time left on screen
var _wall_k := 0.0               ## 0..1 smoothed wall proximity
var _cooldown := 0.0             ## after a loss, ignore drifting briefly


func setup(c: RigidBody3D, h: CanvasLayer) -> void:
	car = c
	hud = h
	car.hit_wall.connect(_on_hit)


func chain_value() -> int:
	var k := 1.3 if car and str(car.get("ability")) == "traverso" else 1.0
	return int(chain * k) * mult


func update(delta: float) -> void:
	if not active or car == null:
		return
	for k in _tags.keys():
		_tags[k] -= delta
		if _tags[k] <= 0.0:
			_tags.erase(k)
	_cooldown = maxf(_cooldown - delta, 0.0)
	var deg := rad_to_deg(absf(car.drift_angle))
	var kmh: float = car.speed_kmh
	var sliding: bool = car.drifting and deg > MIN_DEG and kmh > MIN_KMH and car.grounded_count >= 3 and _cooldown <= 0.0
	if deg > 115.0 and car.drifting and chain > 0.0:
		_lose("TESTACODA")
		return
	if sliding:
		var side := signf(car.drift_angle)
		if not _was_drifting:
			# New segment: linked to the chain if inside the grace window.
			if chain > 0.0:
				_bump_mult("LINK")
			_seg_t = 0.0
			_long_awarded = 0
			_seg_side = side
		elif side != _seg_side and deg > 15.0:
			# Swung through to the other side without straightening: a transition.
			_seg_side = side
			chain += 250.0
			_bump_mult("CAMBIO LATO")
		_seg_t += delta
		_grace = GRACE
		# Base rate: angle above the threshold x speed.
		var rate := (minf(deg, 70.0) - 8.0) * kmh * 0.11
		var bonus := 1.0
		_wall_k = lerpf(_wall_k, _wall_proximity(), clampf(delta * 8.0, 0.0, 1.0))
		if _wall_k > 0.15:
			bonus += _wall_k * 1.2
			_tag("VICINO AL MURO", 0.6)
		if deg > 45.0:
			bonus += 0.3
			_tag("ANGOLO ESTREMO", 0.5)
		if kmh > 120.0:
			bonus += 0.25
			_tag("ALTA VELOCITÀ", 0.5)
		chain += rate * bonus * delta
		# Long drift: a lump + multiplier every 3 s held in one slide.
		var longs := int(_seg_t / 3.0)
		if longs > _long_awarded:
			_long_awarded = longs
			chain += 600.0 * longs
			_bump_mult("DRIFT LUNGO" if longs == 1 else "DRIFT INFINITO")
	else:
		_wall_k = 0.0
		if chain > 0.0:
			_grace -= delta
			if kmh < 15.0:
				_bank()     # rolled to a stop: keep what was earned
			elif _grace <= 0.0:
				_bank()
	_was_drifting = sliding
	if hud and hud.has_method("drift_update"):
		hud.drift_update(chain_value(), mult, clampf(_grace / GRACE, 0.0, 1.0) if chain > 0.0 else 0.0, sliding, _tags.keys())


## Clipping zone hit while sliding: raw points into the chain and a multiplier step.
func clip_bonus(pts: float) -> void:
	if not active:
		return
	chain += pts
	_grace = GRACE
	_bump_mult("CLIP!")


## Flush the chain (end of race).
func flush() -> void:
	if chain > 0.0:
		_bank()


func reset_chain() -> void:
	chain = 0.0
	mult = 1
	_grace = 0.0
	_was_drifting = false
	_tags.clear()


func _bump_mult(tag: String) -> void:
	if mult < MAX_MULT:
		mult += 1
	_tag(tag, 1.1)
	Sfx.ui("drift_link", -8.0, 0.9 + mult * 0.05)


func _tag(t: String, dur: float) -> void:
	_tags[t] = maxf(_tags.get(t, 0.0), dur)


func _bank() -> void:
	var pts := chain_value()
	total += pts
	best_chain = maxi(best_chain, pts)
	reset_chain()
	if pts > 0:
		banked.emit(pts)
		if hud and hud.has_method("drift_banked"):
			hud.drift_banked(pts)
		Sfx.ui("drift_bank", -4.0)


func _lose(reason: String) -> void:
	var pts := chain_value()
	reset_chain()
	_cooldown = 0.8
	if pts > 0:
		lost.emit(pts, reason)
		if hud and hud.has_method("drift_lost"):
			hud.drift_lost(pts, reason)
		Sfx.ui("drift_fail", -4.0)


func _on_hit(strength: float) -> void:
	if chain > 0.0 and strength > 3.0:
		_lose("MURO!")


## 0..1: how close the car's flanks / tail are to a wall (rays sideways and diagonally back).
func _wall_proximity() -> float:
	var space := car.get_world_3d().direct_space_state
	var b := car.global_basis
	var o := car.global_position + b.y * 0.6
	var best := WALL_RANGE + 2.0
	var dirs: Array[Vector3] = [b.x, -b.x, (b.z + b.x).normalized(), (b.z - b.x).normalized(), b.z]
	for i in dirs.size():
		var d: Vector3 = dirs[i]
		var reach := 0.95 if i < 2 else 2.2     # half width / tail length from the centre
		var q := PhysicsRayQueryParameters3D.create(o, o + d * (reach + WALL_RANGE), 1)
		q.exclude = [car.get_rid()]
		var h := space.intersect_ray(q)
		if h.is_empty():
			continue
		var n: Vector3 = h["normal"]
		if absf(n.y) > 0.6:
			continue    # ground / ramps are not walls
		best = minf(best, o.distance_to(h["position"]) - reach)
	return clampf(1.0 - best / WALL_RANGE, 0.0, 1.0)
