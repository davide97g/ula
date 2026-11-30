extends Node
## Autoload "Sounds": one-shots from assets/audio/ula/sfx/<name>.wav (missing files are
## silently skipped, so the game runs before the audio is generated), 2D or positional.

const DIR := "res://assets/audio/ula/sfx/%s.wav"
const POOL := 16

var _cache := {}
var _p3: Array[AudioStreamPlayer3D] = []
var _p2: Array[AudioStreamPlayer] = []
var _i3 := 0
var _i2 := 0


func _ready() -> void:
	for i in POOL:
		var a := AudioStreamPlayer3D.new()
		a.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
		a.unit_size = 6.0
		a.max_distance = 120.0
		a.attenuation_filter_cutoff_hz = 9000.0
		add_child(a)
		_p3.append(a)
	for i in 6:
		var a := AudioStreamPlayer.new()
		a.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
		add_child(a)
		_p2.append(a)


func stream(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var path := DIR % name
	var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
	_cache[name] = s
	return s


## A loop WAV (L + 0.25 s tail copy of the head, tools/build_ula_audio.py): loop over L.
static func loop_wav(s: AudioStream) -> AudioStream:
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			return s   # loop points set in the .import (compressed data: no frame count here)
		var frames := w.data.size() / (2 * (2 if w.stereo else 1))
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = maxi(frames - int(0.25 * w.mix_rate), 1)
	return s


func play3d(name: String, pos: Vector3, db := 0.0, pitch := 1.0) -> void:
	var s := stream(name)
	if s == null:
		return
	var a := _p3[_i3]
	_i3 = (_i3 + 1) % POOL
	a.stream = s
	a.volume_db = db
	a.pitch_scale = pitch * randf_range(0.95, 1.05)
	if a.is_inside_tree():
		a.global_position = pos
		a.play()


func play(name: String, db := 0.0) -> void:
	var s := stream(name)
	if s == null:
		return
	var a := _p2[_i2]
	_i2 = (_i2 + 1) % _p2.size()
	a.stream = s
	a.volume_db = db
	a.play()
