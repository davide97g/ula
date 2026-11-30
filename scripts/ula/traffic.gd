extends Node
## Traffic and parked cars around the player. Moving cars are full car.gd cars driven by
## drive_ai.gd on the real roads (so any of them can be carjacked); parked cars line the
## residential streets with their handbrake on. Both are recycled: spawned out of sight in a
## ring around the player, removed when far behind.

const DriveAi := preload("res://scripts/ula/drive_ai.gd")

const MOVING := 14
const PARKED := 22
const RING_MIN := 70.0
const RING_MAX := 240.0
const DESPAWN := 330.0

var game: Node3D
var density := 1.0
var moving: Array[RigidBody3D] = []
var parked: Array[RigidBody3D] = []
var _rng := RandomNumberGenerator.new()
var _t := 0.0


func start() -> void:
	_rng.randomize()
	density = float(Game.settings.get("traffic_density", 1.0))
	for i in 10:
		_spawn_parked(8.0, 120.0)
	# one dream car right next to the spawn: the first thing to steal
	var c: RigidBody3D = game.spawn_car("m3e46", Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(14.0, game.ow.height(14.0, 20.0) + 0.6, 20.0)))
	c.handbrake = true
	c.set_meta("label", "La M3 di Zio Bepi")
	parked.append(c)


func debug_line() -> String:
	return "mov %d park %d" % [moving.size(), parked.size()]


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	if int(_t * 2.0) == int((_t - delta) * 2.0):
		return
	var p: Vector3 = game.player_pos()
	var cam: Camera3D = game.current_camera()
	for list in [moving, parked]:
		for c: RigidBody3D in list.duplicate():
			if not is_instance_valid(c):
				list.erase(c)
				continue
			if c == game.car or c.get_meta("player", false) or c.has_meta("mission"):
				list.erase(c)   # the player's now (or a mission's): no longer traffic
				continue
			var d := c.global_position.distance_to(p)
			var lost: bool = c.global_position.y < game.ow.height(c.global_position.x, c.global_position.z) - 4.0
			if d > DESPAWN and not _seen(cam, c.global_position) or lost or not game.ow.ready_at(c.global_position):
				list.erase(c)
				c.queue_free()
	var want_moving := int(MOVING * density * (0.55 if game.is_night() else 1.0))
	if moving.size() < want_moving:
		_spawn_moving(p, cam)
	if parked.size() < PARKED:
		_spawn_parked(RING_MIN, RING_MAX, cam)


func _seen(cam: Camera3D, pos: Vector3) -> bool:
	return cam != null and cam.is_position_in_frustum(pos) and cam.global_position.distance_to(pos) < 260.0


func _pick_kind() -> String:
	var r := _rng.randf()
	if r < 0.06:
		return ["rs3", "giulia", "m5", "g63", "rs6", "m3e46"][_rng.randi() % 6]
	if r < 0.1:
		return "truck"
	return ["hatch", "hatch", "hatch", "kei", "minivan", "minivan", "taxi"][_rng.randi() % 7]


func _spawn_moving(p: Vector3, cam: Camera3D) -> void:
	var s: Dictionary = game.ow.random_road_spot(p, RING_MIN, RING_MAX, _rng, 2)
	if s.is_empty() or _seen(cam, s.pos) or _crowded(s.pos, 12.0):
		return
	var r = s.road
	var right := Vector3(-s.fwd.z, 0, s.fwd.x)
	var pos: Vector3 = s.pos + right * (0.0 if r.oneway else clampf(r.width * 0.25, 1.3, 2.6))
	pos.y = game.ow.height(pos.x, pos.z) + 0.5
	var c: RigidBody3D = game.spawn_car(_pick_kind(), Transform3D(Basis.looking_at(s.fwd, Vector3.UP), pos))
	c.add_to_group("traffic")
	var ai := DriveAi.new()
	ai.name = "DriveAi"
	ai.car = c
	ai.ow = game.ow
	ai.cruise = _rng.randf_range(10.0, 14.0)
	c.add_child(ai)
	ai.start_on(r, s.i, s.dir)
	c.linear_velocity = s.fwd * 6.0
	moving.append(c)


func _spawn_parked(rmin: float, rmax: float, cam: Camera3D = null) -> void:
	var s: Dictionary = game.ow.random_road_spot(game.player_pos(), rmin, rmax, _rng, 2)
	if s.is_empty() or s.road.rank > 3 or (cam and _seen(cam, s.pos)) or _crowded(s.pos, 9.0):
		return
	var r = s.road
	var right := Vector3(-s.fwd.z, 0, s.fwd.x)
	var pos: Vector3 = s.pos + right * (r.width * 0.5 - 1.1)
	pos.y = game.ow.height(pos.x, pos.z) + 0.4
	# not on a junction
	var occ: Array = game.ow.world.nodes.get(game.ow.world._key(Vector2(r.pts[s.i].x, r.pts[s.i].y)), [])
	if occ.size() > 1 and Vector2(r.pts[s.i]).distance_to(Vector2(pos.x, pos.z)) < 14.0:
		return
	var kind := _pick_kind()
	if kind in ["truck"]:
		kind = "minivan"
	var c: RigidBody3D = game.spawn_car(kind, Transform3D(Basis.looking_at(s.fwd, Vector3.UP), pos))
	c.handbrake = true
	c.set_meta("owned_by_npc", true)
	parked.append(c)


func _crowded(pos: Vector3, d: float) -> bool:
	for c: RigidBody3D in get_tree().get_nodes_in_group("cars"):
		if c.global_position.distance_to(pos) < d:
			return true
	return false
