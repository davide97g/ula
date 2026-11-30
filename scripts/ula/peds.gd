extends Node
## People of Le Alte: walkers on the sidewalks and footways, groups hanging out (places.gd
## adds those), drivers thrown out of their cars. They scatter from danger (a speeding car,
## a punch, sirens), get knocked down by cars and fists, and get back up.

const Person := preload("res://scripts/ula/person.gd")

const WALKERS := 28
const RING_MIN := 25.0
const RING_MAX := 170.0
const DESPAWN := 220.0

var game: Node3D
var peds: Array = []            ## Ped nodes
var _rng := RandomNumberGenerator.new()
var _t := 0.0


class Ped extends CharacterBody3D:
	var person: Node3D
	var mode := "walk"          ## walk, hang, flee, down, stand
	var road                    ## walk: road being followed
	var i := 0
	var dir := 1
	var side := 0.0
	var speed := 1.3
	var t := 0.0
	var danger := Vector3.ZERO
	var home := Vector3.ZERO    ## hang: spot to stay around
	var face_to := Vector3.ZERO
	var keep := false           ## hangout peds belong to a place: never recycled by distance
	var line := ""              ## what they say when you get close
	var said_t := 0.0


func start() -> void:
	_rng.randomize()
	game.player.punched.connect(_on_punch)


func debug_line() -> String:
	var n := 0
	for p: Ped in peds:
		if p.mode == "walk":
			n += 1
	return "peds %d walk %d" % [peds.size(), n]


func make_ped(pos: Vector3, fwd: Vector3, look: Dictionary = {}) -> Ped:
	var p := Ped.new()
	p.collision_layer = 4
	p.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	cs.shape = cap
	cs.position = Vector3(0, 0.85, 0)
	p.add_child(cs)
	p.person = Person.new()
	p.person.look = look if not look.is_empty() else Person.random_look(_rng)
	p.add_child(p.person)
	add_child(p)
	p.global_position = pos
	p.person.rotation.y = atan2(-fwd.x, -fwd.z)
	p.add_to_group("peds")
	p.speed = _rng.randf_range(1.1, 1.6)
	peds.append(p)
	return p


func _spawn_walker(cam: Camera3D) -> void:
	var s: Dictionary = game.ow.random_walk_spot(game.player_pos(), RING_MIN, RING_MAX, _rng)
	if s.is_empty():
		return
	if cam and cam.is_position_in_frustum(s.pos) and cam.global_position.distance_to(s.pos) < 70.0:
		return
	var p := make_ped(s.pos, s.fwd)
	p.mode = "walk"
	p.road = s.road
	p.i = s.i
	p.dir = s.dir
	p.side = s.side


## A driver pulled out of a stolen car: lands beside it and runs away.
func eject_driver(car: RigidBody3D, at: Vector3) -> void:
	at.y = game.ow.height(at.x, at.z)
	var p := make_ped(at, -car.global_basis.x)
	_scare(p, car.global_position)
	Sounds.play3d("whistle", at, -4.0)


func _scare(p: Ped, from: Vector3) -> void:
	if p.mode == "down":
		return
	p.mode = "flee"
	p.t = 0.0
	p.danger = from


func _on_punch(target: Node3D) -> void:
	if target is Ped:
		knock(target, game.player.global_position, 3.0)
		if game.sys("police"):
			game.sys("police").crime("assault", target.global_position)
		for q: Ped in peds:
			if q != target and q.global_position.distance_to(target.global_position) < 18.0:
				_scare(q, target.global_position)


func knock(p: Ped, from: Vector3, force: float) -> void:
	if p.mode == "down":
		return
	p.mode = "down"
	p.t = 0.0
	var away := p.global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	p.velocity = away * force
	p.person.rotation.y = atan2(away.x, away.z)   # falls on its back, away from the hit
	p.person.set_state("down")
	Sounds.play3d("punch_%d" % (randi() % 3), p.global_position, -4.0, 0.8)


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	var pp: Vector3 = game.player_pos()
	var car: RigidBody3D = game.car
	var cam: Camera3D = game.current_camera()
	if int(_t * 2.0) != int((_t - delta) * 2.0):
		for p: Ped in peds.duplicate():
			if not is_instance_valid(p):
				peds.erase(p)
				continue
			var d := p.global_position.distance_to(pp)
			if (not p.keep and d > DESPAWN) or not game.ow.ready_at(p.global_position):
				peds.erase(p)
				p.queue_free()
		var walkers := 0
		for p: Ped in peds:
			if not p.keep:
				walkers += 1
		if walkers < int(WALKERS * (0.5 if game.is_night() else 1.0)):
			_spawn_walker(cam)
	# danger from cars (the player's and the police)
	for p: Ped in peds:
		p.t += delta
		var pos := p.global_position
		for c: RigidBody3D in [car] + get_tree().get_nodes_in_group("police_cars"):
			if c == null or not is_instance_valid(c):
				continue
			var rel := pos - c.global_position
			rel.y = 0.0
			var v := c.linear_velocity
			var spd := v.length()
			if spd > 3.5 and rel.length() < 2.4 and p.mode != "down":
				knock(p, c.global_position, spd * 0.6)
				if c == car:
					game.car_cam.shake = 0.4
					if game.sys("police"):
						game.sys("police").crime("hit_ped", pos)
			elif spd > 9.0 and rel.length() < 14.0 and rel.normalized().dot(v.normalized()) > 0.6 and p.mode in ["walk", "hang", "stand"]:
				_scare(p, c.global_position)
		_move(p, delta)


func _move(p: Ped, delta: float) -> void:
	var person: Node3D = p.person
	match p.mode:
		"down":
			p.velocity = p.velocity.move_toward(Vector3.ZERO, delta * 6.0)
			p.global_position += p.velocity * delta
			p.global_position.y = game.ow.height(p.global_position.x, p.global_position.z)
			person.speed = 0.0
			if p.t > 6.0:
				person.set_state("walk")
				p.mode = "flee"
				p.t = 0.0
				p.danger = p.global_position + Vector3(randf() - 0.5, 0, randf() - 0.5)
		"flee":
			var away := p.global_position - p.danger
			away.y = 0.0
			away = away.normalized() if away.length() > 0.1 else -person.global_basis.z
			_step(p, away, 5.2, delta)
			if p.t > 7.0:
				p.mode = "stand" if p.keep else "walk_reacquire"
		"walk_reacquire":
			var near: Array = game.ow.nearest_road(p.global_position, false)
			if near.is_empty():
				p.mode = "stand"
			else:
				p.road = near[0]
				p.i = near[1]
				p.dir = 1 if randf() < 0.5 else -1
				p.side = (p.road.width * 0.5 + 0.85) * (1.0 if randf() < 0.5 else -1.0) if p.road.drivable else 0.0
				p.mode = "walk"
		"walk":
			var r = p.road
			if r == null or r.dead:
				p.mode = "stand"
				return
			var j: int = clampi(p.i, 0, r.pts.size() - 1)
			var a: Vector2 = r.pts[clampi(j - p.dir, 0, r.pts.size() - 1)]
			var b: Vector2 = r.pts[clampi(j + p.dir, 0, r.pts.size() - 1)]
			var tdir := (b - a).normalized() if a != b else Vector2.RIGHT
			var off := Vector2(-tdir.y, tdir.x) * p.side * float(p.dir)
			var goal: Vector2 = r.pts[j] + off
			var here := Vector2(p.global_position.x, p.global_position.z)
			if here.distance_to(goal) < 1.2:
				p.i += p.dir
				if p.i < 0 or p.i >= r.pts.size():
					p.dir = -p.dir
					p.i = clampi(p.i, 0, r.pts.size() - 1)
					if randf() < 0.6:
						_next_road(p)
				return
			var g := (goal - here).normalized()
			_step(p, Vector3(g.x, 0, g.y), p.speed, delta)
		"hang", "stand":
			person.speed = 0.0
			person.set_state("dance" if p.has_meta("dance") else ("talk" if p.get_instance_id() % 2 == 0 else "walk"))
			if p.face_to != Vector3.ZERO:
				var d := p.face_to - p.global_position
				person.rotation.y = lerp_angle(person.rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-delta * 3.0))
			# chatty: a line when the player walks by
			p.said_t -= delta
			if p.line != "" and p.said_t <= 0.0 and game.car == null and p.global_position.distance_to(game.player.global_position) < 3.2:
				p.said_t = 25.0
				game.notify.emit(p.line, "talk")


func _next_road(p: Ped) -> void:
	var r = p.road
	var end: Vector2 = r.pts[r.pts.size() - 1 if p.dir < 0 else 0]
	var occ: Array = game.ow.world.nodes.get(game.ow.world._key(end), [])
	var opts: Array = []
	for o: Array in occ:
		var r2 = game.ow.world.roads[o[0]]
		if r2 == r or r2.dead or r2.water:
			continue
		if r2.sidewalks or r2.kind in ["footway", "pedestrian", "living_street", "path", "residential"]:
			opts.append(o)
	if opts.is_empty():
		return
	var o: Array = opts[randi() % opts.size()]
	var r2 = game.ow.world.roads[o[0]]
	p.road = r2
	p.i = o[1]
	p.dir = 1 if o[1] == 0 else -1
	p.side = (r2.width * 0.5 + 0.85) * (1.0 if randf() < 0.5 else -1.0) if r2.sidewalks else 0.0


func _step(p: Ped, dir: Vector3, spd: float, delta: float) -> void:
	var person: Node3D = p.person
	var np: Vector3 = p.global_position + dir * spd * delta
	np.y = game.ow.height(np.x, np.z)
	p.global_position = np
	person.speed = spd
	person.set_state("walk")
	person.rotation.y = lerp_angle(person.rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-delta * 8.0))


func scare_all(from: Vector3, radius: float) -> void:
	for p: Ped in peds:
		if p.global_position.distance_to(from) < radius:
			_scare(p, from)
