extends Node
## Car radio: four stations of Le Alte "on air" all the time (switching tunes into the middle
## of the song, like a real broadcast) + OFF. , / . (or d-pad) change station; a stolen car
## keeps whatever the owner was listening to. On foot: the street ambience (day / night).

const STATIONS := [
	["RADIO ALTE", "drill · 142 bpm", "radio_alte_drill"],
	["RADIO BAZAR", "trap col bazar dentro", "radio_bazar"],
	["AFRO CECCATO", "afrobeats & amapiano", "radio_afro"],
	["DEMBOW 246", "reggaeton sulla regionale", "radio_dembow"],
]

var game: Node3D
var station := 0                ## index in STATIONS, -1 = off
var _streams: Array = []
var _player: AudioStreamPlayer
var _amb: AudioStreamPlayer
var _amb_night := false
var _t0 := 0.0
var _show_t := 0.0


func start() -> void:
	for s: Array in STATIONS:
		var p := "res://assets/audio/ula/music/%s.ogg" % s[2]
		var st: AudioStream = load(p) if ResourceLoader.exists(p) else null
		if st is AudioStreamOggVorbis:
			(st as AudioStreamOggVorbis).loop = true
		_streams.append(st)
	_player = AudioStreamPlayer.new()
	_player.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	_player.volume_db = -3.0
	add_child(_player)
	_amb = AudioStreamPlayer.new()
	_amb.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	_amb.volume_db = -14.0
	add_child(_amb)
	_t0 = Time.get_ticks_msec() / 1000.0
	game.entered_car.connect(_on_enter)
	game.left_car.connect(func(_c: RigidBody3D) -> void: _player.stop())


func _on_enter(c: RigidBody3D) -> void:
	if not c.has_meta("radio"):
		c.set_meta("radio", randi() % STATIONS.size())
	station = int(c.get_meta("radio"))
	if str(c.get_meta("kind", "")) == "police":
		station = -1
	_tune()


func _tune() -> void:
	_show_t = 3.0
	if station < 0 or _streams[station] == null:
		_player.stop()
		return
	var st: AudioStream = _streams[station]
	_player.stream = st
	var on_air := fmod(Time.get_ticks_msec() / 1000.0 - _t0 + station * 37.0, maxf(st.get_length(), 1.0))
	_player.play(on_air)


func now_text() -> String:
	if game.car == null or _show_t <= 0.0:
		return ""
	if station < 0:
		return "RADIO SPENTA"
	return "%s  ·  %s" % [STATIONS[station][0], STATIONS[station][1]]


func _process(delta: float) -> void:
	if game == null:
		return
	_show_t -= delta
	if game.car:
		var d := 0
		if Input.is_action_just_pressed("radio_next"):
			d = 1
		elif Input.is_action_just_pressed("radio_prev"):
			d = -1
		if d != 0:
			station = posmod(station + 1 + d, STATIONS.size() + 1) - 1
			game.car.set_meta("radio", station)
			Sounds.play("radio_tune", -8.0)
			_tune()
	# ambience on foot
	var night: bool = game.is_night()
	if game.car == null:
		if not _amb.playing or night != _amb_night:
			_amb_night = night
			var p := "res://assets/audio/ula/amb/%s.wav" % ("street_night" if night else "street_day")
			if ResourceLoader.exists(p):
				var s: AudioStream = load(p)
				_amb.stream = Sounds.loop_wav(s)
				_amb.play()
	elif _amb.playing:
		_amb.stop()
