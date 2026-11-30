extends Node3D
## One race: builds the track, spawns the player + AI cars, countdown, progress/laps,
## positions, drift scoring, nitro refill by style, respawn (R), finish -> results signal.

const TrackBuilder := preload("res://scripts/track/track_builder.gd")
const CorridorTrack := preload("res://scripts/track/corridor_track.gd")
const Car := preload("res://scripts/car/car.gd")
const CarVisual := preload("res://scripts/car/car_visual.gd")
const CarStats := preload("res://scripts/car/car_stats.gd")
const PlayerInput := preload("res://scripts/car/player_input.gd")
const AiDriver := preload("res://scripts/race/ai_driver.gd")
const ChaseCamera := preload("res://scripts/core/chase_camera.gd")
const NightEnv := preload("res://scripts/core/night_env.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const CarAudio := preload("res://scripts/audio/car_audio.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const DriftScorer := preload("res://scripts/race/drift_scorer.gd")
const Ghost := preload("res://scripts/race/ghost.gd")
const ClipZones := preload("res://scripts/race/clip_zones.gd")

signal finished(result: Dictionary)
signal quit_requested
signal ready_to_race

var event := {}
var track: Node3D
var player: RigidBody3D
var cars: Array = []            ## all cars, player first
var visuals: Array = []
var ais: Array = []
var camera: Camera3D
var hud: CanvasLayer
var env: WorldEnvironment
var audio: Node

var state := "loading"          ## loading, intro, countdown, racing, done
var t_state := 0.0
var race_time := 0.0
var progress := []              ## per car: {lap, idx, dist, finished, time, last_cp}
var lap_start := 0.0
var best_lap := 0.0
var last_lap := 0.0
# drift
var drift_score := 0
var drifter: Node              ## DriftScorer (every race type: style counts everywhere)
var near_misses := 0           ## civilian traffic passed at speed within a hand's width
var _near_cool := {}           ## vehicle body id -> cooldown (s)
const NEAR_GAP := 1.1          ## m between the two bodies' sides
const NEAR_BONUS := 60         ## yen per near miss at the finish
var _rng := RandomNumberGenerator.new()
var _player_hits := 0
var ghost: Node3D              ## best-lap ghost (circuit / time / drift on this track)
var clips: Node3D              ## drift clipping zones (drift events)
var drag: Node                 ## drag.gd (drag events)
var _street := ""
var track_id := ""
var new_lap_record := false

const AI_COLORS := ["#ff3e2a", "#25c8ff", "#ffc400", "#c32bff", "#3cff6e", "#f2f2f4"]
## Rivals: cars of the player's class first, then the others (CarStats.CARS order).
static func rival_cars(player_car: String) -> Array:
	var cls: String = CarStats.CARS.get(player_car, {}).get("class", "B")
	var same: Array = []
	var rest: Array = []
	for id: String in CarStats.CARS:
		if id == player_car:
			continue
		(same if CarStats.CARS[id].get("class", "") == cls else rest).append(id)
	same.shuffle()
	return same + rest


func setup(ev: Dictionary, player_cfg: Dictionary) -> void:
	event = ev
	_rng.seed = hash(ev.get("id", "x"))
	env = (preload("res://scripts/core/vicenza_env.gd") if ev.has("route") else NightEnv).new()
	add_child(env)
	if ev.has("route"):
		track = CorridorTrack.new()
		track.name = "Track"
		add_child(track)
		await track.build(str(ev.route))
	else:
		track = TrackBuilder.new()
		track.name = "Track"
		add_child(track)
		track.build(str(ev.get("track", "shinkai")))   # [world hook] event may pick the track (e.g. "kaigan")
	preload("res://scripts/world/world_life.gd").spawn(self, track, ev)   # [world hook] traffic + night mood (scripts/world/)
	var n_ai := int(ev.get("ai", 0))
	var rivals := rival_cars(str(player_cfg.get("car", "rs3")))
	_spawn_car(player_cfg, 0, true)
	for k in n_ai:
		var cfg := CarStats.default_config(rivals[k % rivals.size()])
		cfg["paint"] = CarStats.CARS[cfg["car"]]["colors"][_rng.randi_range(0, 1)]
		cfg["vinyl"] = _rng.randi_range(0, CarStats.VINYLS.size() - 1)
		cfg["vis"]["widebody"] = _rng.randi_range(0, 2)
		cfg["vis"]["spoiler"] = _rng.randi_range(0, 5)
		cfg["vis"]["bumper_f"] = _rng.randi_range(0, 3)
		cfg["vis"]["rim"] = _rng.randi_range(0, 5)
		cfg["neon"] = 1
		cfg["neon_color"] = CarStats.NEON[_rng.randi() % CarStats.NEON.size()]
		# AI performance scales with event difficulty and the player's upgrades.
		var lvl := clampi(int(round(float(CarStats.perf_value(player_cfg)) / 9.0 + ev.get("skill", 0.8) * 1.5 - 1.0)), 0, 3)
		for p in CarStats.PERF_ORDER:
			cfg["perf"][p] = lvl
		_spawn_car(cfg, k + 1, false)
	camera = ChaseCamera.new()
	camera.target = player
	camera.mode = int(Game.settings.get("camera", 0))
	add_child(camera)
	camera.make_current()
	camera.snap()
	env.set_follow(camera)
	env.rain.emitting = bool(Game.settings.get("rain", true))
	env.set_quality(int(Game.settings.get("quality", 2)))
	if track is CorridorTrack:
		env.world = track.world
		env.set_time(str(ev.get("time", "notte")), bool(ev.get("wet", false)))
	hud = Hud.new()
	add_child(hud)
	hud.car = player
	hud.set_track(track)
	hud.others = cars.slice(1)
	audio = CarAudio.new()
	add_child(audio)
	audio.setup(player)
	drifter = DriftScorer.new()
	drifter.name = "DriftScorer"
	add_child(drifter)
	drifter.setup(player, hud)
	# Style pays in every race: a banked drift chain refills nitrous.
	drifter.banked.connect(func(pts: int) -> void:
		if player.nos_capacity > 0.0:
			player.nos = minf(player.nos + clampf(pts / 30000.0, 0.03, 0.35), 1.0))
	if ev.get("type") == "drag":
		drag = preload("res://scripts/race/drag.gd").new()
		drag.name = "Drag"
		add_child(drag)
		drag.setup(self, track, player, hud, -1.0)
		drag.blown.connect(func() -> void:
			await get_tree().create_timer(1.6).timeout
			_finish())
		for a in ais:
			drag.rivals.append([a.car, 1.0, 0])
	if ev.get("type") == "drift":
		player.drift_mode = true
		clips = ClipZones.new()
		clips.name = "ClipZones"
		add_child(clips)
		clips.setup(track, drifter, player, hud)
	track_id = str(ev.get("route", ev.get("track", "shinkai")))
	if track is CorridorTrack:
		track.watch = cars.duplicate()
	if bool(Game.settings.get("ghost", true)) and ev.get("type") != "drift":
		ghost = Ghost.new()
		ghost.name = "Ghost"
		add_child(ghost)
		ghost.setup(track_id, player, player_cfg)
	for c in cars:
		progress.append({"lap": 0, "idx": 0, "dist": 0.0, "finished": false, "time": 0.0, "half": false})
		_freeze(c, true)
	if ev.get("type") in ["drift", "time"]:
		for c in cars.slice(1):
			c.queue_free()
	state = "intro"
	t_state = 0.0
	ready_to_race.emit()


func _spawn_car(cfg: Dictionary, slot: int, is_player: bool) -> void:
	var c: RigidBody3D = Car.new()
	c.name = "Player" if is_player else "AI_%d" % slot
	c.apply_stats(CarStats.compute(cfg))
	c.manual = is_player and bool(Game.settings.get("manual", false))
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.76, 0.75, 4.25)
	shape.shape = bs
	shape.position = Vector3(0, 0.68, 0)
	c.add_child(shape)
	var vis: Node3D = CarVisual.new()
	vis.car = c
	c.add_child(vis)
	add_child(c)
	vis.set_config(cfg)
	c.set_wheels(vis.wheel_positions, vis.wheel_radius)
	c.reset_to(track.start_transform(slot))
	c.surface_wet = 1.0
	cars.append(c)
	visuals.append(vis)
	if is_player:
		player = c
		var pi := PlayerInput.new()
		pi.car = c
		c.add_child(pi)
		c.shifted.connect(_on_player_shift)
		c.hit_wall.connect(func(s: float) -> void:
			_player_hits += 1
			camera.shake = minf(1.0, s / 10.0)
			Input.start_joy_vibration(0, clampf(s / 12.0, 0.2, 1.0), clampf(s / 8.0, 0.3, 1.0), 0.25)
			if audio:
				audio.impact(s))
	else:
		c.drift_entry_assist = false
		var ai := AiDriver.new()
		ai.car = c
		ai.track = track
		ai.skill = float(event.get("skill", 0.85)) * _rng.randf_range(0.97, 1.03)
		ai.lane = _rng.randf_range(-2.0, 2.0)
		ai.player = player
		ai.enabled = false
		c.add_child(ai)
		ais.append(ai)


func _freeze(c: RigidBody3D, on: bool) -> void:
	c.launch_hold = on


func _on_player_shift(_g: int, up: bool) -> void:
	if audio:
		audio.shift(up)


func _physics_process(delta: float) -> void:
	if state == "loading":
		return
	t_state += delta
	match state:
		"intro":
			if t_state > 1.0:
				state = "countdown"
				t_state = 0.0
				hud.show_center("3", "", 0.9)
				Sfx.ui("count_beep")
		"countdown":
			var n := 3 - int(t_state)
			if n >= 1 and str(n) != hud._center.text:
				hud.show_center(str(n), "", 0.9)
				Sfx.ui("count_beep")
			if t_state >= 3.0:
				state = "racing"
				t_state = 0.0
				hud.show_center("VIA!", "", 0.8, Color("#19e3ff"))
				Sfx.ui("count_go")
				var launch_rpm: float = player.rpm / player.redline
				for c in cars:
					if is_instance_valid(c):
						_freeze(c, false)
				# Launch: revs in the sweet spot at the green light = perfect start.
				var lc: bool = str(player.get("ability")) == "launch"
				for a in ais:   # rivals with launch control get theirs too
					if a.car != player and str(a.car.get("ability")) == "launch":
						a.car.apply_central_impulse(-a.car.global_basis.z * a.car.mass * 4.0)
				if lc or (launch_rpm > 0.55 and launch_rpm < 0.8):
					hud.show_center("VIA!", "LAUNCH CONTROL" if lc else "PARTENZA PERFETTA", 1.2, Color("#c8ff1a"))
					player.apply_central_impulse(-player.global_basis.z * player.mass * (6.0 if lc else 3.0))
					player.nos = minf(player.nos + 0.15, 1.0)
					Input.start_joy_vibration(0, 0.6, 0.4, 0.3)
				elif launch_rpm >= 0.94:
					hud.show_center("VIA!", "Pattinamento!", 1.0, Color("#ff6a1a"))
				for a in ais:
					a.enabled = true
				lap_start = 0.0
		"racing":
			race_time += delta
			_update_progress(delta)
			_update_drift(delta)
			if ghost:
				ghost.update(race_time)
			if clips:
				clips.update(delta, progress[0]["idx"])
			_update_rumble()
			if Input.is_action_just_pressed("reset_car"):
				_respawn(player, 0)
		"done":
			player.controls_enabled = false
			player.throttle = 0.0
			player.brake = 0.4
	if Input.is_action_just_pressed("camera"):
		camera.cycle()
		Game.settings["camera"] = camera.mode
		if state == "racing":
			hud.show_center("", "VISUALE  " + camera.mode_name(), 1.0, Color("#19e3ff"))
	_update_hud()


func _update_progress(delta: float) -> void:
	var m: int = track.pts.size()
	var laps := int(event.get("laps", 1))
	for k in cars.size():
		var c: RigidBody3D = cars[k]
		if not is_instance_valid(c):
			continue
		var pr: Dictionary = progress[k]
		if pr["finished"]:
			continue
		var prev: int = pr["idx"]
		var idx: int = track.nearest_sample(c.global_position, prev, 40)
		if track.has_method("surface_at") and (Engine.get_physics_frames() + k) % 6 == 0:
			c.set("offroad", track.surface_at(c.global_position, prev) == "off")
		if not bool(track.layout.get("closed", true)):
			# Point to point: progress is the share of the route, finish past the last metres.
			idx = maxi(idx, prev - 2) if absi(idx - prev) < 60 else prev
			pr["idx"] = idx
			pr["lap"] = 1
			pr["dist"] = float(idx) / float(m - 1)
			if k > 0 and k - 1 < ais.size():
				ais[k - 1].my_progress = track.dists[idx]
				ais[k - 1].player_progress = track.dists[progress[0]["idx"]]
			if idx >= track.finish_index():
				pr["finished"] = true
				pr["time"] = race_time
				if k == 0:
					_finish()
			# Fell through the ground or launched far off the road: back on the route.
			if absf(c.global_position.y - track.pts[idx].y) > 25.0:
				_respawn(c, k)
			continue
		# Lap crossing: index wraps from the end back to the start; must have passed half.
		if idx > m * 0.45 and idx < m * 0.55:
			pr["half"] = true
		var start_i := int(float(track.layout.get("start_offset", 40.0)) / track.STEP)
		var crossed := prev < start_i and idx >= start_i and absi(idx - prev) < 50
		if crossed and (pr["half"] or pr["lap"] == 0):
			pr["lap"] += 1
			pr["half"] = false
			if k == 0 and pr["lap"] > 1:
				last_lap = race_time - lap_start
				if best_lap <= 0.0 or last_lap < best_lap:
					best_lap = last_lap
				lap_start = race_time
				var rec := false
				if event.get("type") != "drift":
					rec = Game.record_lap(track_id, last_lap)
					new_lap_record = new_lap_record or rec
				if ghost:
					ghost.lap_done(last_lap)
				var sub := "Ultimo: %s" % hud.fmt_time(last_lap)
				if rec:
					sub = "NUOVO RECORD  %s" % hud.fmt_time(last_lap)
				if pr["lap"] <= laps:
					hud.show_center("GIRO %d" % pr["lap"], sub, 1.6, Color("#c8ff1a") if rec else Color("#19e3ff"))
					Sfx.ui("lap")
				elif rec:
					hud.style_pop("NUOVO RECORD DEL GIRO", Color("#c8ff1a"))
				# drift: bank on lap
			if k == 0 and pr["lap"] == 1:
				lap_start = race_time
			if k == 0 and ghost and pr["lap"] <= laps:
				ghost.begin(race_time)
			if pr["lap"] > laps:
				pr["finished"] = true
				pr["time"] = race_time
				if k == 0:
					_finish()
		pr["idx"] = idx
		var lap_frac := float((idx - start_i + m) % m) / m
		pr["dist"] = maxf(pr["lap"] - 1, 0) + lap_frac
		if k > 0 and k - 1 < ais.size():
			ais[k - 1].my_progress = pr["dist"] * track.length
			ais[k - 1].player_progress = progress[0]["dist"] * track.length
		# Wrong-way / off-track auto respawn for AI.
		if k > 0 and c.global_position.y < -5.0:
			_respawn(c, k)
	# Time-trial fail
	if event.get("type") == "time" and race_time > float(event.get("target_time", 120.0)) + 30.0:
		_finish()
	_update_slipstream()
	# Nitro refill: draft / near-miss light version, drifting and speed.
	if player.nos_capacity > 0.0 and not player.nos_active:
		var gain := 0.0
		if player.drifting:
			gain += 0.05
		if player.speed_kmh > 180.0:
			gain += 0.012
		gain += float(player.get("slip")) * 0.04
		if str(player.get("ability")) == "bombola":
			gain *= 1.5
		player.nos = minf(player.nos + gain * delta, 1.0)
	for k in range(1, cars.size()):
		var c2: RigidBody3D = cars[k]
		if is_instance_valid(c2) and c2.nos_capacity > 0.0:
			c2.nos = minf(c2.nos + 0.02 * delta, 1.0)


## Slipstream: a car within 30 m behind another, roughly in line, gets slip 0..1.
func _update_slipstream() -> void:
	for a: RigidBody3D in cars:
		if not is_instance_valid(a):
			continue
		var best := 0.0
		var fwd := -a.global_basis.z
		if a.linear_velocity.length() > 20.0:
			for b: RigidBody3D in cars:
				if b == a or not is_instance_valid(b):
					continue
				var d := b.global_position - a.global_position
				var ahead := d.dot(fwd)
				if ahead < 3.0 or ahead > 30.0:
					continue
				var lat := absf(d.dot(a.global_basis.x))
				if lat < 2.2:
					best = maxf(best, 1.0 - ahead / 30.0 * 0.6)
		a.set("slip", move_toward(float(a.get("slip")), best, 0.05))


func _update_drift(delta: float) -> void:
	drifter.update(delta)
	drift_score = drifter.total
	_update_near_miss(delta)


## Traffic near miss: overtaking or threading past a civilian vehicle at speed, close but
## clean, gives nitro and a cash bonus (paid at the finish). A hit cancels it.
func _update_near_miss(delta: float) -> void:
	var tr: Node = track.get("traffic")
	if tr == null or not is_instance_valid(tr):
		return
	for k in _near_cool.keys():
		_near_cool[k] -= delta
		if _near_cool[k] <= -10.0:
			_near_cool.erase(k)
	if player.speed_kmh < 70.0:
		return
	var ppos := player.global_position
	for v in tr.get("vehicles"):
		var body: Node3D = v.get("body")
		if body == null or not is_instance_valid(body):
			continue
		var id := body.get_instance_id()
		if _near_cool.get(id, -99.0) > 0.0:
			continue
		var lp := body.global_transform.affine_inverse() * ppos
		if absf(lp.y) > 2.5:
			continue
		var half_len: float = float(v["len"]) * 0.5
		# Alongside (overlapping lengthwise) and just to the side.
		if absf(lp.z) > half_len + 1.0:
			continue
		var gap := absf(lp.x) - float(v["half_w"]) - 0.9
		if gap < -0.1 or gap > NEAR_GAP:
			continue
		var rel := player.linear_velocity.length() - float(v["v"])
		if rel < 8.0:
			continue
		_near_cool[id] = 6.0
		# Confirm only if still clean shortly after (no contact while passing).
		var hits_before := _player_hits
		get_tree().create_timer(0.35).timeout.connect(func() -> void:
			if _player_hits != hits_before or state != "racing":
				return
			near_misses += 1
			if player.nos_capacity > 0.0:
				player.nos = minf(player.nos + 0.08, 1.0)
			if hud.has_method("style_pop"):
				hud.style_pop("SFIORATO!  +NITRO" if player.nos_capacity > 0.0 else "SFIORATO!")
			Sfx.ui("drift_link", -6.0, 1.3))


func _respawn(c: RigidBody3D, k: int) -> void:
	var idx: int = progress[k]["idx"]
	var p: Vector3 = track.pts[idx] + Vector3.UP * 0.6
	var xf := Transform3D(Basis.looking_at(track.tans[idx], Vector3.UP), p)
	c.reset_to(xf)
	if k == 0:
		drifter.reset_chain()
		camera.snap()
		if ghost:
			ghost.invalidate()


func _positions() -> Array:
	var order := []
	for k in cars.size():
		if is_instance_valid(cars[k]):
			var pr: Dictionary = progress[k]
			var score: float = pr["dist"] + (1000.0 - pr["time"] * 0.001 if pr["finished"] else 0.0)
			order.append([score, k])
	order.sort_custom(func(a, b) -> bool: return a[0] > b[0])
	return order


func _update_hud() -> void:
	var order := _positions()
	var pos := 1
	for i in order.size():
		if order[i][1] == 0:
			pos = i + 1
	hud.race_info = {
		"pos": pos, "total": order.size(), "lap": maxi(progress[0]["lap"], 1) if progress.size() > 0 else 1,
		"laps": int(event.get("laps", 1)), "time": race_time, "lap_time": race_time - lap_start if state == "racing" else 0.0,
		"best": best_lap, "type": event.get("type", "circuit"),
		"score": drift_score, "target": event.get("target", 0), "target_time": event.get("target_time", 0.0),
	}
	if track.has_method("street_at") and progress.size() > 0:
		var pi: int = progress[0]["idx"]
		_update_gaps(order)
		_update_turn(pi)
		if not bool(track.layout.get("closed", true)):
			hud.race_info["to_go"] = maxf(float(track.dists[track.finish_index()]) - float(track.dists[pi]), 0.0)
		# Street name banner when it changes (the real roads are the point of the game).
		var st: String = track.street_at(pi)
		if st != "" and st != _street and state in ["racing", "countdown", "intro"]:
			_street = st
			hud.toast(st.to_upper())


## Seconds to the car ahead / behind (distance along the route over the player's speed).
func _update_gaps(order: Array) -> void:
	hud.race_info.erase("gap_ahead")
	hud.race_info.erase("gap_behind")
	if order.size() < 2 or str(event.get("type", "")) == "drift":
		return
	var me := -1
	for i in order.size():
		if order[i][1] == 0:
			me = i
	var m := float(track.length) * maxf(float(event.get("laps", 1)), 1.0)
	var v := maxf(player.linear_velocity.length(), 15.0)
	var my_d := float(progress[0]["dist"])
	if me > 0:
		var a: float = progress[order[me - 1][1]]["dist"]
		hud.race_info["gap_ahead"] = maxf((a - my_d) * (m if bool(track.layout.get("closed", true)) else float(track.length)) / maxf(float(event.get("laps", 1)), 1.0) / v, 0.0)
	if me >= 0 and me < order.size() - 1:
		var b: float = progress[order[me + 1][1]]["dist"]
		hud.race_info["gap_behind"] = maxf((my_d - b) * (m if bool(track.layout.get("closed", true)) else float(track.length)) / maxf(float(event.get("laps", 1)), 1.0) / v, 0.0)


## Big chevrons before a sharp bend (>= 55° within the next 40..160 m).
func _update_turn(pi: int) -> void:
	if not hud.has_method("set_turn"):
		return
	var n: int = track.pts.size()
	var closed := bool(track.layout.get("closed", true))
	var step: float = track.STEP
	var v := maxf(player.linear_velocity.length(), 10.0)
	var from := int(clampf(v * 1.2, 30.0, 70.0) / step)
	var to := int(clampf(v * 4.0, 90.0, 180.0) / step)
	for k in range(from, to, 3):
		var i0 := pi + k
		var i1 := pi + k + int(30.0 / step)
		if closed:
			i0 = posmod(i0, n)
			i1 = posmod(i1, n)
		elif i1 >= n:
			break
		var t0: Vector3 = track.tans[i0]
		var t1: Vector3 = track.tans[i1]
		var ang := acos(clampf(Vector2(t0.x, t0.z).normalized().dot(Vector2(t1.x, t1.z).normalized()), -1.0, 1.0))
		if ang > deg_to_rad(55.0):
			var left := t0.cross(t1).y > 0.0
			hud.set_turn(-1.0 if left else 1.0, k * step)
			return
	hud.set_turn(0.0, 0.0)


func _finish() -> void:
	if state == "done":
		return
	state = "done"
	drifter.flush()
	drifter.active = false
	drift_score = drifter.total
	var order := _positions()
	var place := 1
	for i in order.size():
		if order[i][1] == 0:
			place = i + 1
	var typ: String = event.get("type", "circuit")
	var won := place == 1
	if typ == "drift":
		won = drift_score >= int(event.get("target", 0))
		place = 1 if won else 2
	elif typ == "time":
		won = race_time <= float(event.get("target_time", 120.0))
		place = 1 if won else 2
	elif typ == "drag" and drag and drag.dead:
		won = false
		place = cars.size()
	var reward := int(event.get("reward", 1000))
	var paid := reward if won else (int(reward * 0.35) if place == 2 else int(reward * 0.15))
	paid += near_misses * NEAR_BONUS
	if typ in ["sprint", "drag"] and not (drag and drag.dead) and progress[0]["finished"]:
		new_lap_record = Game.record_lap(track_id, race_time) or new_lap_record
	var drift_rec := false
	if typ == "drift" and drift_score > 0:
		drift_rec = Game.record_drift(track_id, drift_score)
	var result := {"place": place, "won": won, "time": race_time, "best": best_lap, "score": drift_score,
		"reward": paid, "type": typ, "event": event, "near_misses": near_misses,
		"lap_record": new_lap_record, "drift_record": drift_rec, "track": track_id,
		"shifts": drag.shifts if drag else [], "top_kmh": drag.top_kmh if drag else 0.0,
		"blown": drag.dead if drag else false}
	hud.show_center("1°!" if won else "%d°" % place, "Arrivo  %s" % hud.fmt_time(race_time), 3.0,
		Color("#c8ff1a") if won else Color("#ff6a1a"))
	Sfx.ui("finish")
	# Finish-line slow motion, eased back to normal speed.
	Engine.time_scale = 0.3
	Input.start_joy_vibration(0, 0.5, 0.5, 0.4)
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_interval(0.7)
	tw.tween_property(Engine, "time_scale", 1.0, 0.8)
	await get_tree().create_timer(3.0, true, false, true).timeout
	finished.emit(result)


var _pause: CanvasLayer


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.stop_joy_vibration(0)


## Gamepad rumble: nitro roar and a light buzz while sliding (impacts pulse from hit_wall).
func _update_rumble() -> void:
	if Input.get_connected_joypads().is_empty():
		return
	if player.nos_active:
		Input.start_joy_vibration(0, 0.12, 0.3, 0.1)
	elif player.drifting and player.speed_kmh > 40.0:
		Input.start_joy_vibration(0, 0.08, 0.0, 0.1)


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("pause") and _pause == null:
		_open_pause()
		get_viewport().set_input_as_handled()


func _open_pause() -> void:
	const UiTheme := preload("res://scripts/ui/ui_theme.gd")
	get_tree().paused = true
	_pause = CanvasLayer.new()
	_pause.layer = 20
	_pause.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(dim)
	var v := VBoxContainer.new()
	v.theme = UiTheme.get_theme()
	v.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	v.position = Vector2(120, -120)
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	v.add_child(UiTheme.label("PAUSA", "Title", 48))
	var close := func() -> void:
		get_tree().paused = false
		_pause.queue_free()
		_pause = null
	for item in [["CONTINUA", close], ["ESCI DALLA GARA", func() -> void:
			close.call()
			quit_requested.emit()]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(420, 56)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(item[1])
		b.mouse_entered.connect(b.grab_focus)
		v.add_child(b)
	(v.get_child(1) as Button).grab_focus.call_deferred()
