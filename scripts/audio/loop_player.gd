extends Node3D
## One continuous sound layer (engine layer, tyre noise, ambience bed, emitter) with a
## live `volume` (linear) and `pitch`. Starts itself when audible, stops after being silent.
##
## Desktop: one player, the WAV loops natively over [0, L) (sound_lib.loop_stream).
## Web: sample playback restarts finished loops from JS ('ended' event → new buffer source),
## which leaves a gap. There we play the file once per voice and, when the content clock
## reaches L, start a second voice at 0 and crossfade over the duplicated TAIL (both voices
## hold identical audio there, so a linear fade is seamless up to frame-timing slop).
##
## positional = true → AudioStreamPlayer3D voices at this node's position (configure_3d()).

const SoundLib := preload("res://scripts/audio/sound_lib.gd")
const SILENT := 0.0008       ## below this volume the layer counts as silent
const STOP_AFTER := 0.4      ## s of silence before the voices are stopped
const XFADE := 0.18          ## s (content time) of the crossfade, < SoundLib.TAIL

var volume := 0.0
var pitch := 1.0
var gain_db := 0.0           ## static trim added to every voice

var _stream: AudioStream
var _len := 1.0
var _dual := false
var _voices: Array[Node] = []
var _cur := 0
var _pos := 0.0              ## content seconds of the current voice
var _xf := -1.0              ## crossfade progress 0..1, -1 = none
var _playing := false
var _silent_for := 0.0
var _set_db: Array[float] = [-200.0, -200.0]
var _set_pitch: Array[float] = [-1.0, -1.0]
var _random_start := true


## sound: e.g. "car/gravel". bus: SoundLib.BUS_*.
func setup(sound: String, bus: StringName, positional := false, random_start := true) -> void:
	_dual = SoundLib.dual_loops()
	_stream = SoundLib.loop_stream(sound)
	_random_start = random_start
	if _stream == null:
		return
	_len = SoundLib.loop_length(_stream)
	for i in (2 if _dual else 1):
		var p: Node
		if positional:
			var p3 := AudioStreamPlayer3D.new()
			p3.attenuation_filter_cutoff_hz = 20500.0
			p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			p = p3
		else:
			p = AudioStreamPlayer.new()
		p.set("stream", _stream)
		p.set("bus", bus)
		add_child(p)
		_voices.append(p)


func configure_3d(unit_size: float, max_distance: float, panning := 1.0) -> void:
	for p in _voices:
		var p3 := p as AudioStreamPlayer3D
		if p3:
			p3.unit_size = unit_size
			p3.max_distance = max_distance
			p3.panning_strength = panning


func is_playing() -> bool:
	return _playing


## Call every frame (owners batch their layers in their own _process).
func tick(delta: float) -> void:
	if _voices.is_empty():
		return
	var audible := volume > SILENT
	if not _playing:
		if audible:
			_start()
		else:
			return
	if audible:
		_silent_for = 0.0
	else:
		_silent_for += delta
		if _silent_for > STOP_AFTER:
			stop()
			return
	if _dual:
		if delta > 0.2:
			# Long hitch / hidden tab: the voices ran out meanwhile. Restart cleanly.
			_restart_at(fmod(_pos + delta * pitch, _len))
		else:
			_advance(delta)
	_apply()


func stop() -> void:
	for p in _voices:
		p.call("stop")
	_playing = false
	_xf = -1.0
	_silent_for = 0.0


func _start() -> void:
	_restart_at(randf() * _len if _random_start else 0.0)


func _restart_at(at: float) -> void:
	for p in _voices:
		p.call("stop")
	_cur = 0
	_xf = -1.0
	_pos = at
	_set_db = [-200.0, -200.0]
	_set_pitch = [-1.0, -1.0]
	_apply()  # volume/pitch before play: no click
	_voices[0].call("play", at)
	_playing = true
	_silent_for = 0.0


func _advance(delta: float) -> void:
	_pos += delta * pitch
	if _xf < 0.0 and _pos >= _len:
		var nxt := 1 - _cur
		_xf = 0.0
		_set_db[nxt] = -200.0
		_apply()
		_voices[nxt].call("play", _pos - _len)
	if _xf >= 0.0:
		_xf = clampf((_pos - _len) / XFADE, 0.0, 1.0)
		if _xf >= 1.0:
			_voices[_cur].call("stop")
			_cur = 1 - _cur
			_pos -= _len
			_xf = -1.0


func _apply() -> void:
	var v := volume * db_to_linear(gain_db)
	if _xf >= 0.0:
		_set_voice(_cur, v * (1.0 - _xf))
		_set_voice(1 - _cur, v * _xf)
	else:
		_set_voice(_cur, v)


func _set_voice(i: int, v: float) -> void:
	var p := _voices[i]
	var db := SoundLib.lin_db(v)
	# Every change is a JS call per voice on the web: skip the inaudible ones.
	if absf(db - _set_db[i]) > 0.15:
		_set_db[i] = db
		p.set("volume_db", db)
	var ps := clampf(pitch, 0.25, 4.0)
	if absf(ps - _set_pitch[i]) > 0.002:
		_set_pitch[i] = ps
		p.set("pitch_scale", ps)
