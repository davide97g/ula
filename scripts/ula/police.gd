extends Node
## Heat ("CALORE", 0..5 stars) and the Polizia Locale. Crimes add heat when someone sees them;
## patrol cars spawn out of sight and chase on the real roads (drive_ai "pursue"); on foot,
## officers get out and run at you. Out of their sight long enough the heat cools down one
## star at a time. Stopped next to a cop for 2 s = BECCATO (busted): fine, back home.

const DriveAi := preload("res://scripts/ula/drive_ai.gd")

signal heat_changed(level: int)
signal busted

const CRIME := {"theft": 0.6, "carjack": 1.0, "police_car": 2.0, "assault": 0.8, "hit_ped": 1.2,
	"hit_cop": 2.5, "tag_seen": 0.4, "speeding": 0.15}
const UNITS := [1, 1, 2, 3, 4, 5]          ## cars around per star (0 = one patrol cruising)
const COOL := [0.0, 14.0, 20.0, 26.0, 34.0, 45.0]   ## s out of sight to drop one star

var game: Node3D
var heat := 0.0                ## 0..5 (stars = floor)
var level := 0
var cars: Array[RigidBody3D] = []
var _rng := RandomNumberGenerator.new()
var _unseen := 0.0
var _bust_t := 0.0
var _siren: AudioStreamPlayer3D
var _t := 0.0
var _seen_now := false


func start() -> void:
	_rng.randomize()
	_siren = AudioStreamPlayer3D.new()
	_siren.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	_siren.max_distance = 260.0
	_siren.unit_size = 18.0
	add_child(_siren)
	var s: AudioStream = Sounds.stream("siren_loop")
	if s:
		_siren.stream = Sounds.loop_wav(s)


func debug_line() -> String:
	return "heat %.1f lvl %d cops %d" % [heat, level, cars.size()]


## A crime at `at`: heat goes up if a witness or a cop is near (or always for big ones).
func crime(kind: String, at: Vector3) -> void:
	var w := 0.0
	for p in get_tree().get_nodes_in_group("peds"):
		if (p as Node3D).global_position.distance_to(at) < 30.0:
			w += 1.0
	var cop_near := false
	for c in cars:
		if is_instance_valid(c) and c.global_position.distance_to(at) < 60.0:
			cop_near = true
	var add: float = CRIME.get(kind, 0.5)
	if not cop_near and w < 1.0 and kind in ["theft", "tag_seen"]:
		return
	heat = clampf(heat + add * (1.6 if cop_near else 1.0), 0.0, 5.0)
	_unseen = 0.0
	_update_level()


func clear() -> void:
	heat = 0.0
	_update_level()
	for c in cars:
		if is_instance_valid(c):
			c.queue_free()
	cars.clear()


func _update_level() -> void:
	var l := int(floor(heat + 0.001))
	if heat > 0.0 and l == 0 and heat >= 0.5:
		l = 1
	if l != level:
		level = l
		heat_changed.emit(level)


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	var pp: Vector3 = game.player_pos()
	# seen by a cop?
	_seen_now = false
	for c in cars:
		if is_instance_valid(c) and c.global_position.distance_to(pp) < 90.0:
			_seen_now = true
	if level > 0:
		if _seen_now:
			_unseen = 0.0
		else:
			_unseen += delta
			if _unseen > COOL[level]:
				_unseen = 0.0
				heat = maxf(float(level) - 1.0, 0.0)
				_update_level()
	# speeding in front of a cop
	if game.car and game.car.linear_velocity.length() > 22.0 and _seen_now and level == 0 and _rng.randf() < delta:
		crime("speeding", pp)
	# units
	if int(_t * 2.0) != int((_t - delta) * 2.0):
		for c in cars.duplicate():
			if not is_instance_valid(c) or c == game.car:
				cars.erase(c)
				continue
			if c.global_position.distance_to(pp) > 420.0 or (level == 0 and c.global_position.distance_to(pp) > 330.0):
				cars.erase(c)
				c.queue_free()
		if cars.size() < UNITS[level]:
			_spawn_unit(pp)
	for c in cars:
		if not is_instance_valid(c):
			continue
		var lights := c.get_node_or_null("PoliceLights")
		if lights:
			lights.on = level > 0
		var ai := c.get_node_or_null("DriveAi")
		if ai:
			ai.mode = "pursue" if level > 0 else "cruise"
			ai.target = game.player_node()
	# siren on the nearest unit
	var near: RigidBody3D = null
	var nd := 1e9
	for c in cars:
		if is_instance_valid(c) and c.global_position.distance_to(pp) < nd:
			nd = c.global_position.distance_to(pp)
			near = c
	if near and level > 0:
		_siren.global_position = near.global_position
		if _siren.stream and not _siren.playing:
			_siren.play()
	elif _siren.playing:
		_siren.stop()
	# busted: slow / on foot right next to a cop car
	var slow: bool = game.car == null or game.car.linear_velocity.length() < 1.5
	if level > 0 and near and nd < (6.0 if game.car else 4.0) and slow:
		_bust_t += delta
		if _bust_t > 2.0:
			_bust_t = 0.0
			busted.emit()
	else:
		_bust_t = maxf(_bust_t - delta, 0.0)
	# hitting a cop car on purpose
	if game.car:
		for c in cars:
			if is_instance_valid(c) and c.global_position.distance_to(game.car.global_position) < 4.6 \
					and (game.car.linear_velocity - c.linear_velocity).length() > 9.0 and not c.has_meta("hit_cd"):
				c.set_meta("hit_cd", true)
				crime("hit_cop", c.global_position)
				get_tree().create_timer(2.0).timeout.connect(func() -> void:
					if is_instance_valid(c):
						c.remove_meta("hit_cd"))


func bust_progress() -> float:
	return _bust_t / 2.0


func _spawn_unit(pp: Vector3) -> void:
	var cam: Camera3D = game.current_camera()
	var s: Dictionary = game.ow.random_road_spot(pp, 120.0 if level > 0 else 90.0, 260.0, _rng, 2)
	if s.is_empty():
		return
	if cam and cam.is_position_in_frustum(s.pos) and cam.global_position.distance_to(s.pos) < 150.0:
		return
	var pos: Vector3 = s.pos
	pos.y = game.ow.height(pos.x, pos.z) + 0.5
	var c: RigidBody3D = game.spawn_car("police", Transform3D(Basis.looking_at(s.fwd, Vector3.UP), pos))
	c.add_to_group("police_cars")
	var ai := DriveAi.new()
	ai.name = "DriveAi"
	ai.car = c
	ai.ow = game.ow
	ai.cruise = 12.0
	ai.mode = "pursue" if level > 0 else "cruise"
	ai.target = game.player_node()
	c.add_child(ai)
	ai.start_on(s.road, s.i, s.dir)
	cars.append(c)
