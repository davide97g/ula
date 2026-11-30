extends RefCounted
## Shared audio helpers: stream cache, bus layout, one-shot helpers.
##
## Sounds live in res://assets/audio/<group>/<name>.(wav|ogg) and are built by
## tools/build_audio.py (credits: assets/audio/CREDITS.md). Loop files carry a duplicated
## TAIL at the end (see loop_player.gd), so their musical length is get_length() - TAIL.
##
## Web export (no threads) plays everything as Web Audio *samples*: volume, pitch_scale,
## bus volumes and 3D attenuation/panning work; bus effects, AudioStreamGenerator and meta
## streams (Randomizer, Polyphonic, Interactive) do not, so nothing here uses them.

const ROOT := "res://assets/audio/"
const TAIL := 0.25   ## s duplicated at the end of every loop file (tools/build_audio.py)

const BUS_CAR := &"Car"          ## engine, tyres, horn (local and remote cars)
const BUS_FX := &"Effects"       ## impacts, thumps, props knocking
const BUS_AMB := &"Ambience"
const BUS_UI := &"UI"
const BUS_MUSIC := &"Music"      ## wander music (wander_music.gd)

static var _cache := {}


static func is_web() -> bool:
	return OS.has_feature("web")


## Web sample playback restarts loops on 'ended' (audible gap): loop by crossfading two
## voices there. `--audio-dual-loop` forces that path on desktop for testing.
static func dual_loops() -> bool:
	return is_web() or "--audio-dual-loop" in OS.get_cmdline_user_args()


## "car/horn" -> AudioStream (wav or ogg). Null (with a warning) if missing.
static func stream(sound: String) -> AudioStream:
	if _cache.has(sound):
		return _cache[sound]
	var s: AudioStream = null
	for ext in [".wav", ".ogg"]:
		if ResourceLoader.exists(ROOT + sound + ext):
			s = load(ROOT + sound + ext)
			break
	if s == null:
		push_warning("sound not found: " + sound)
	_cache[sound] = s
	return s


## Stream prepared for looping: on desktop the WAV loops natively over [0, length - TAIL).
static func loop_stream(sound: String) -> AudioStream:
	var s := stream(sound)
	if s is AudioStreamWAV and not dual_loops() and not s.has_meta("loop_ready"):
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int((w.get_length() - TAIL) * w.mix_rate)
		w.set_meta("loop_ready", true)
	return s


static func loop_length(s: AudioStream) -> float:
	return maxf(0.1, s.get_length() - TAIL)


## Bus layout (Master <- Car, Effects, Ambience, UI, Music) lives in res://default_bus_layout.tres.
## It must be static: on the web (sample playback) AudioServer.add_bus at runtime rewires the
## Web Audio graph wrongly (Master ends up sending into a child bus, nothing reaches the
## speakers). This fallback only covers a missing layout file (desktop/dev).
static func ensure_buses() -> void:
	for b in [BUS_CAR, BUS_FX, BUS_AMB, BUS_UI, BUS_MUSIC]:
		if AudioServer.get_bus_index(b) < 0:
			var i := AudioServer.bus_count
			AudioServer.add_bus(i)
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, &"Master")


## Drop cached streams (exit cleanup).
static func clear_cache() -> void:
	_cache.clear()


static func lin_db(v: float) -> float:
	return linear_to_db(maxf(v, 0.00001))


## Fire-and-forget 3D one-shot at `pos` (frees itself).
static func oneshot_3d(parent: Node, sound: String, pos: Vector3, volume_db := 0.0, pitch := 1.0,
		bus := BUS_FX, unit_size := 8.0, max_distance := 120.0) -> AudioStreamPlayer3D:
	var s := stream(sound)
	if s == null or parent == null or not parent.is_inside_tree():
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.bus = bus
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.attenuation_filter_cutoff_hz = 20500.0  # no low-pass (not available as samples anyway)
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	# Safety net: don't rely on `finished` alone (sample playback on the web).
	var wr: WeakRef = weakref(p)
	p.get_tree().create_timer(s.get_length() / maxf(pitch, 0.1) + 1.0).timeout.connect(
		func() -> void:
			var n: Object = wr.get_ref()
			if n:
				(n as Node).queue_free())
	return p
