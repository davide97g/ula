extends Node3D
## One session of ULA: Le Alte streamed around the player, on foot or in any car, with the
## systems hung off it (traffic, people, police, tags, places, missions, HUD, radio).
## main.gd creates it after the title screen: `await game.setup()`.

const OpenWorld := preload("res://scripts/ula/open_world.gd")
const Vehicles := preload("res://scripts/ula/vehicles.gd")
const Player := preload("res://scripts/ula/player.gd")
const OrbitCamera := preload("res://scripts/ula/orbit_camera.gd")
const ChaseCamera := preload("res://scripts/core/chase_camera.gd")
const PlayerInput := preload("res://scripts/car/player_input.gd")
const CarAudio := preload("res://scripts/audio/car_audio.gd")
const Env := preload("res://scripts/core/vicenza_env.gd")
const DriveAi := preload("res://scripts/ula/drive_ai.gd")

signal loading(fraction: float, label: String)
signal entered_car(car: RigidBody3D)
signal left_car(car: RigidBody3D)
signal notify(text: String, kind: String)

const SPAWN := Vector3(6.0, 0.0, 14.0)      ## Piazza San Paolo, by the church

var ow: Node3D
var vehicles: Node
var player: CharacterBody3D
var foot_cam: Camera3D
var car_cam: Camera3D
var env: WorldEnvironment
var car: RigidBody3D            ## the car the player drives, or null on foot
var car_audio: Node
var systems := {}               ## name -> node (traffic, peds, police, tags, places, missions, hud, radio)
var clock := 17.5               ## in-game hour (0..24); 1 game hour = 75 real seconds
var paused := false
## Progress (user://ula_save.json)
var money := 150
var respect := 0
var tags_done := {}              ## spot id -> true
var missions_done := {}          ## mission id -> true
var _knock_t := 0.0
const SAVE := "user://ula_save.json"
var _time_name := ""
var _args := {}
var _input: Node


func setup(args: Dictionary = {}) -> void:
	_args = args
	if args.has("hour"):
		clock = float(args["hour"])
	Game.settings["engine_sound"] = "own"
	env = Env.new()
	add_child(env)
	ow = OpenWorld.new()
	ow.name = "World"
	add_child(ow)
	ow.loading.connect(func(f: float, l: String) -> void: loading.emit(f * 0.9, l))
	await ow.build(SPAWN)
	env.world = ow.world
	vehicles = Vehicles.new()
	vehicles.name = "Vehicles"
	add_child(vehicles)
	player = Player.new()
	player.name = "Player"
	player.ow = ow
	add_child(player)
	var y: float = ow.height(SPAWN.x, SPAWN.z)
	player.place(Vector3(SPAWN.x, y + 0.3, SPAWN.z), Vector3(0, 0, -1))
	foot_cam = OrbitCamera.new()
	foot_cam.target = player
	add_child(foot_cam)
	foot_cam.snap_behind(Vector3(0, 0, -1))
	player.cam = foot_cam
	car_cam = ChaseCamera.new()
	add_child(car_cam)
	foot_cam.make_current()
	env.set_follow(foot_cam)
	env.rain.emitting = false
	env.set_quality(int(Game.settings.get("quality", 2)))
	_apply_clock(true)
	ow.focus = player
	loading.emit(0.92, "Gente")
	for s in ["places", "street_life", "traffic", "peds", "police", "tags", "missions", "radio", "hud"]:
		var path := "res://scripts/ula/%s.gd" % s
		if not ResourceLoader.exists(path):
			continue
		var scr: GDScript = load(path)
		if scr == null or not scr.can_instantiate():
			push_error("system %s failed to compile" % s)
			continue
		var n: Node = scr.new()
		n.name = s.capitalize()
		n.set("game", self)
		add_child(n)
		systems[s] = n
	_load()
	for n: Node in systems.values():
		if n.has_method("start"):
			await n.start()
	if sys("police"):
		sys("police").busted.connect(_on_busted)
	loading.emit(1.0, "Pronto")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func sys(name: String) -> Node:
	return systems.get(name)


# --------------------------------------------------------------------------------------
# Cars
# --------------------------------------------------------------------------------------

func spawn_car(kind: String, xf: Transform3D) -> RigidBody3D:
	var c: RigidBody3D = vehicles.make(kind, xf, self)
	c.add_to_group("cars")
	return c


func nearest_car(p: Vector3, max_d := 3.6) -> RigidBody3D:
	var best: RigidBody3D = null
	var bd := max_d
	for c: RigidBody3D in get_tree().get_nodes_in_group("cars"):
		var d := c.global_position.distance_to(p)
		var kind: String = c.get_meta("kind", "")
		var reach := bd + (1.5 if kind in ["truck", "bus", "garbage"] else 0.0)
		if d < reach:
			best = c
			bd = d
	return best


func enter_car(c: RigidBody3D) -> void:
	if c == null or car != null:
		return
	var ai := c.get_node_or_null("DriveAi")
	var had_driver := ai != null
	if ai:
		ai.queue_free()
	var kind: String = c.get_meta("kind", "")
	if had_driver or c.has_meta("owned_by_npc"):
		notify.emit("Auto rubata: %s" % str(c.get_meta("label", "auto")), "crime")
		if sys("peds") and had_driver:
			sys("peds").eject_driver(c, c.global_position - c.global_basis.x * 2.2)
		if sys("police"):
			sys("police").crime("carjack" if had_driver else "theft", c.global_position)
	elif kind == "police" and sys("police"):
		sys("police").crime("police_car", c.global_position)
	car = c
	c.set_meta("player", true)
	c.remove_from_group("traffic")
	c.manual = false
	c.controls_enabled = true
	_input = PlayerInput.new()
	_input.name = "PlayerInput"
	_input.car = c
	c.add_child(_input)
	var vis := c.get_node_or_null("Visual")
	if vis:
		vis.lights_on = clock < 7.0 or clock > 18.5
	player.visible = false
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.collision_layer = 0
	player.collision_mask = 0
	car_cam.target = c
	car_cam.make_current()
	car_cam.snap()
	env.set_follow(car_cam)
	car_audio = CarAudio.new()
	car_audio.name = "CarAudio"
	add_child(car_audio)
	car_audio.setup(c)
	c.hit_wall.connect(_on_car_hit)
	Sounds.play3d("door_close", c.global_position, -6.0)
	ow.focus = c
	entered_car.emit(c)


func exit_car() -> void:
	if car == null:
		return
	var c := car
	if c.linear_velocity.length() > 9.0:
		return
	var side := -c.global_basis.x
	var at := c.global_position + side * 1.6
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(c.global_position + Vector3.UP, at + Vector3.UP, 1 | 2)
	q.exclude = [c.get_rid()]
	if not space.intersect_ray(q).is_empty():
		at = c.global_position - side * 1.6
	at.y = ow.height(at.x, at.z) + 0.2
	if _input:
		_input.queue_free()
		_input = null
	c.throttle = 0.0
	c.brake = 0.0
	c.steer = 0.0
	c.handbrake = true
	c.set_meta("player", false)
	if c.hit_wall.is_connected(_on_car_hit):
		c.hit_wall.disconnect(_on_car_hit)
	var vis := c.get_node_or_null("Visual")
	if vis:
		vis.lights_on = false
	if car_audio:
		car_audio.queue_free()
		car_audio = null
	car = null
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.collision_layer = 4
	player.collision_mask = 1 | 2
	player.visible = true
	player.place(at, -c.global_basis.z)
	foot_cam.snap_behind(-c.global_basis.z)
	foot_cam.make_current()
	env.set_follow(foot_cam)
	Sounds.play3d("door_open", c.global_position, -6.0)
	ow.focus = player
	left_car.emit(c)


func _on_car_hit(s: float) -> void:
	car_cam.shake = minf(1.0, s / 10.0)
	if car_audio:
		car_audio.impact(s)


## Where the player is (on foot or in a car).
func player_pos() -> Vector3:
	return car.global_position if car else player.global_position


func player_node() -> Node3D:
	return car if car else player


func current_camera() -> Camera3D:
	return car_cam if car else foot_cam


# --------------------------------------------------------------------------------------
# Progress
# --------------------------------------------------------------------------------------

func add_money(n: int, why := "") -> void:
	money = maxi(money + n, 0)
	notify.emit(("+€%d" % n if n >= 0 else "-€%d" % -n) + ("  " + why if why != "" else ""), "money")
	if n > 0:
		Sounds.play("cash", -6.0)
	save()


func add_respect(n: int, why := "") -> void:
	respect += n
	notify.emit("+%d RISPETTO%s" % [n, ("  " + why) if why != "" else ""], "respect")
	save()


func save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"money": money, "respect": respect, "tags": tags_done, "missions": missions_done}))


func _load() -> void:
	if _args.has("fresh") or not FileAccess.file_exists(SAVE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if d is Dictionary:
		money = int(d.get("money", money))
		respect = int(d.get("respect", 0))
		tags_done = d.get("tags", {})
		missions_done = d.get("missions", {})


## Busted or knocked out: lose some cash, wake up in Piazza San Paolo.
func respawn(title: String, sub: String, fee: int) -> void:
	if car:
		var c := car
		exit_car()
		c.queue_free()
	if sys("missions"):
		sys("missions").fail("")
	if sys("police"):
		sys("police").clear()
	notify.emit(title + "|" + sub, "big")
	add_money(-mini(fee, money), "")
	player.health = 100.0
	var y: float = ow.height(SPAWN.x, SPAWN.z)
	player.place(Vector3(SPAWN.x, y + 0.3, SPAWN.z), Vector3(0, 0, -1))
	foot_cam.snap_behind(Vector3(0, 0, -1))


func _on_busted() -> void:
	Sounds.play("busted")
	respawn("BECCATO", "La Locale ti ha fermato. Multa e via a casa.", 80 + money / 10)


# --------------------------------------------------------------------------------------
# Frame
# --------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if player == null:
		return
	clock = fmod(clock + delta / 75.0, 24.0)
	_apply_clock(false)
	if Input.is_action_just_pressed("enter_exit"):
		if car:
			exit_car()
		else:
			var c := nearest_car(player.global_position)
			if c:
				enter_car(c)
	_check_player_hit(delta)
	if car == null and Input.is_action_just_pressed("camera"):
		foot_cam.cycle()
		notify.emit("Camera: " + str(foot_cam.MODES[foot_cam.mode].name), "info")
	if car == null and player.person:
		player.person.visible = not foot_cam.fp
	if car:
		player.global_position = car.global_position
		if Input.is_action_just_pressed("camera"):
			car_cam.cycle()
		if Input.is_action_just_pressed("reset_car") and car.linear_velocity.length() < 3.0:
			_flip_car(car)
		if Input.is_action_pressed("horn") and int(Time.get_ticks_msec() / 400) % 2 == 0:
			pass
	if Input.is_action_just_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED


## On foot, hit by a car: knocked down, health down; at zero, STESO.
func _check_player_hit(delta: float) -> void:
	_knock_t = maxf(_knock_t - delta, 0.0)
	if car or _knock_t > 0.0:
		if _knock_t <= 0.0 and player.person.state == "down":
			player.person.set_state("walk")
			player.controls = true
		return
	if player.person.state == "down":
		player.person.set_state("walk")
		player.controls = true
	for c: RigidBody3D in get_tree().get_nodes_in_group("cars"):
		var rel := player.global_position - c.global_position
		rel.y = 0.0
		var v := c.linear_velocity
		if v.length() > 5.0 and rel.length() < 2.6 and rel.normalized().dot(v.normalized()) > 0.2:
			_knock_t = 2.2
			player.health -= v.length() * 3.0
			player.velocity = v * 0.5 + Vector3.UP * 3.0
			player.person.set_state("down")
			player.controls = false
			foot_cam.shake = 0.8
			Sounds.play3d("punch_0", player.global_position, 0.0, 0.7)
			if player.health <= 0.0:
				Sounds.play("ko")
				respawn("STESO", "Ti hanno raccolto dall'asfalto. Spese mediche.", 60)
			return


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _flip_car(c: RigidBody3D) -> void:
	var p := c.global_position
	var fwd := -c.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
	p.y = ow.height(p.x, p.z) + 0.6
	c.reset_to(Transform3D(Basis.looking_at(fwd, Vector3.UP), p))


func time_name() -> String:
	if clock >= 7.0 and clock < 17.5:
		return "giorno"
	if clock >= 17.5 and clock < 19.5 or clock >= 5.5 and clock < 7.0:
		return "tramonto"
	return "notte"


func is_night() -> bool:
	return time_name() == "notte"


func _apply_clock(force: bool) -> void:
	var t := time_name()
	if t != _time_name or force:
		_time_name = t
		env.set_time(t, false)
