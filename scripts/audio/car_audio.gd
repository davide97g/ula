extends Node
## Player car sound: engine (engine_audio.gd layers + turbo/BOV/backfires), tyre screech,
## wet road hiss, wind, nitrous, wall impacts and scrapes. Non-positional (we're in it).

const SoundLib := preload("res://scripts/audio/sound_lib.gd")
const LoopPlayer := preload("res://scripts/audio/loop_player.gd")
const EngineAudio := preload("res://scripts/audio/engine_audio.gd")

var car: RigidBody3D
var engine: Node
var _skid: LoopPlayer
var _soft: LoopPlayer
var _road: LoopPlayer
var _wind: LoopPlayer
var _spray: LoopPlayer
var _rng := RandomNumberGenerator.new()


func setup(c: RigidBody3D) -> void:
	car = c
	SoundLib.ensure_buses()
	engine = EngineAudio.new()
	add_child(engine)
	var eng := str(c.stats.get("engine", "i4"))
	var game := c.get_node_or_null("/root/Game")
	if game:
		eng = game.engine_sound(eng)
	engine.setup(false, eng)
	_skid = _loop("car/skid_asphalt")
	_soft = _loop("car/skid_soft")
	_road = _loop("car/road")
	_wind = _loop("car/wind")
	_spray = _loop("car/rain_tyres")


func _loop(sound: String) -> LoopPlayer:
	var lp := LoopPlayer.new()
	add_child(lp)
	lp.setup(sound, SoundLib.BUS_CAR, false)
	return lp


func _process(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	engine.update(delta, car.rpm, car.throttle, car.boost, car.on_limiter)
	engine.nitrous(car.nos_active)
	var slip := 0.0
	for i in 4:
		if car.wheel_contact[i]:
			slip = maxf(slip, car.wheel_slip[i])
	var kmh: float = car.speed_kmh
	var grounded: bool = car.grounded_count > 0
	var hard := clampf((slip - 0.3) / 0.5, 0.0, 1.0) if grounded else 0.0
	_lvl(_skid, hard * 0.9)
	_pit(_skid, 0.92 + clampf(kmh / 300.0, 0.0, 0.25))
	_lvl(_soft, clampf(slip * 1.5, 0.0, 1.0) * (1.0 - hard) * 0.5 if grounded else 0.0)
	_lvl(_road, clampf(kmh / 120.0, 0.0, 1.0) * 0.55 if grounded else 0.0)
	_pit(_road, 0.8 + clampf(kmh / 250.0, 0.0, 0.6))
	_lvl(_wind, clampf((kmh - 40.0) / 220.0, 0.0, 1.0) * 0.8)
	_pit(_wind, 0.85 + clampf(kmh / 400.0, 0.0, 0.4))
	_lvl(_spray, clampf(kmh / 140.0, 0.0, 1.0) * car.surface_wet * 0.45 if grounded else 0.0)


func shift(up: bool) -> void:
	if engine:
		engine.shift(up)


func impact(strength: float) -> void:
	var s := SoundLib.stream("car/impact_%d" % _rng.randi_range(0, 2))
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = SoundLib.BUS_FX
	p.volume_db = linear_to_db(clampf(strength / 15.0, 0.25, 1.0))
	p.pitch_scale = _rng.randf_range(0.9, 1.1)
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _lvl(lp: LoopPlayer, v: float) -> void:
	lp.volume = v
	lp.tick(get_process_delta_time())


func _pit(lp: LoopPlayer, p: float) -> void:
	lp.pitch = p
