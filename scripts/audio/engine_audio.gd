extends Node3D
## Neon Run engine sound. The car simulates rpm (900..9000), throttle and turbo boost; this
## node turns them into sound:
##
## * 6 rpm layers x on-load / off-load loops (tools/build_audio.py: `car/eng_*` turbo
##   inline-four, `car/eng6_*` inline-six, `car/engr_*` twin-rotor, `car/eng8_*` cross-plane V8,
##   `car/engb_*` flat-four, `car/eng12_*` V12), crossfaded equal-power between the two layers
##   nearest to rpm and pitched by rpm / layer_rpm. Throttle (smoothed) crossfades on <-> off.
## * Turbo whistle loop (`car/turbo_spool`), pitch and volume follow boost.
## * Blow-off valve one-shot (`car/bov_0..2`) when the throttle is lifted with boost > 0.5.
## * Random backfires / crackles (`car/backfire_0..3`) on overrun at high rpm and on the limiter.
## * Rev-limiter fuel cut (on_limiter): the on-load layers chop at ~12 Hz.
## * shift(up): gear-change clunk (`car/shift`), a short throttle dip and sometimes a pop.
## * nitrous(active): purge one-shot (`car/nos_start`) + rush loop (`car/nos_loop`).
##
## Usage:
##   var eng := EngineAudio.new(); car.add_child(eng); eng.setup(false, "i4")
##   eng.update(delta, rpm, throttle, boost, on_limiter)   # every frame
## positional = true -> AudioStreamPlayer3D voices at this node (other cars); false -> 2D
## (the player's own car, listener is the chase camera).

const SoundLib := preload("res://scripts/audio/sound_lib.gd")
const LoopPlayer := preload("res://scripts/audio/loop_player.gd")

const LAYER_RPM: Array[float] = [1000.0, 2500.0, 4000.0, 5500.0, 7000.0, 8500.0]
const PREFIX := {"i4": "car/eng_", "i6": "car/eng6_", "rotary": "car/engr_", "v8": "car/eng8_",
	"flat4": "car/engb_", "v12": "car/eng12_", "deep": "car/engd_"}
## Per-character extras: overrun pop frequency multiplier, level trim (dB).
const CHARACTER := {
	"i4": {"pops": 1.0, "gain": 0.0}, "i6": {"pops": 0.8, "gain": 0.0},
	"rotary": {"pops": 1.6, "gain": -0.5}, "v8": {"pops": 1.3, "gain": 0.5},
	"flat4": {"pops": 1.2, "gain": 0.0}, "v12": {"pops": 0.5, "gain": 0.0},
	"deep": {"pops": 1.4, "gain": 0.5},
}
const BOV_SOUNDS := ["car/bov_0", "car/bov_1", "car/bov_2"]
const BACKFIRE_SOUNDS := ["car/backfire_0", "car/backfire_1", "car/backfire_2", "car/backfire_3"]
const BOV_MIN_BOOST := 0.5       ## boost needed (recently) for the valve to vent
const BACKFIRE_RPM := 4200.0     ## overrun pops above this
const LIMITER_PERIOD := 0.085    ## s per fuel-cut cycle on the limiter
const LIMITER_CUT := 0.035       ## s of each cycle with the fuel cut
const IDLE_RPM := 900.0
const MAX_RPM := 9000.0
const UNIT_SIZE := 7.0           ## 3D attenuation (positional only)
const MAX_DISTANCE := 180.0

var master := 1.0                ## overall gain (fade in/out, distance culling, pause)
var character := "i4"            ## "i4" | "i6" | "rotary" | "v8" | "flat4" | "v12" (PREFIX)
var rpm := IDLE_RPM
var engine_load := 0.0           ## smoothed effective throttle 0..1 (what the layers hear)
var boost := 0.0                 ## smoothed boost 0..1
var engine_gain_db := 0.0        ## trims (dB) per part
var turbo_gain_db := 0.0
var fx_gain_db := 0.0
var pop_rate := 1.0              ## backfire frequency multiplier (0 = never)

var _on: Array = []              ## LoopPlayer per layer, on-load
var _off: Array = []             ## LoopPlayer per layer, off-load
var _turbo: LoopPlayer
var _nos: LoopPlayer
var _voices: Array = []          ## one-shot players (round robin)
var _next_voice := 0
var _positional := false
var _ready_ok := false
var _rng := RandomNumberGenerator.new()

var _prev_throttle := 0.0
var _boost_hold := 0.0           ## recent peak boost (slow decay): the valve vents what was built
var _bov_cool := 0.0
var _pop_cool := 0.0
var _lift_t := 99.0              ## s since the throttle was last lifted
var _lim_t := 0.0
var _dip := 0.0                  ## s of forced throttle dip left (gear change)
var _pending_pop := -1.0         ## s until a scheduled pop (after an upshift)
var _nos_on := false
var _nos_vol := 0.0


func setup(positional: bool, p_character := "i4") -> void:
	_rng.randomize()
	_positional = positional
	character = p_character if PREFIX.has(p_character) else "i4"
	var ch: Dictionary = CHARACTER.get(character, CHARACTER["i4"])
	pop_rate = float(ch["pops"])
	engine_gain_db = float(ch["gain"])
	for c in get_children():
		c.queue_free()
	_on.clear()
	_off.clear()
	_voices.clear()
	var prefix: String = PREFIX[character]
	for i in LAYER_RPM.size():
		_on.append(_loop(prefix + "on_%d" % i))
		_off.append(_loop(prefix + "off_%d" % i))
	_turbo = _loop("car/turbo_spool")
	_nos = _loop("car/nos_loop")
	for i in 5:
		var p: Node
		if positional:
			var p3 := AudioStreamPlayer3D.new()
			p3.unit_size = UNIT_SIZE
			p3.max_distance = MAX_DISTANCE
			p3.attenuation_filter_cutoff_hz = 20500.0
			p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			p = p3
		else:
			p = AudioStreamPlayer.new()
		p.name = "OneShot%d" % i
		p.set("bus", SoundLib.BUS_CAR)
		add_child(p)
		_voices.append(p)
	_ready_ok = true


func _loop(sound: String) -> LoopPlayer:
	var lp := LoopPlayer.new()
	lp.name = sound.get_file()
	add_child(lp)
	lp.setup(sound, SoundLib.BUS_CAR, _positional)
	if _positional:
		lp.configure_3d(UNIT_SIZE, MAX_DISTANCE)
	return lp


## rpm: engine speed (900..9000). throttle: pedal 0..1. boost: turbo boost 0..1 (0 for NA).
## on_limiter: the engine is bouncing off the rev limiter this frame.
func update(delta: float, p_rpm: float, throttle: float, p_boost: float, on_limiter: bool) -> void:
	if not _ready_ok:
		return
	throttle = clampf(throttle, 0.0, 1.0)
	p_boost = clampf(p_boost, 0.0, 1.0)
	rpm = clampf(p_rpm, 500.0, 9800.0)
	_bov_cool -= delta
	_pop_cool -= delta
	_lift_t += delta

	# Effective throttle the layers hear: fuel cut on the limiter, dip during a shift.
	var want := throttle
	if on_limiter:
		_lim_t += delta
		if fmod(_lim_t, LIMITER_PERIOD) < LIMITER_CUT:
			want = 0.0
	else:
		_lim_t = 0.0
	if _dip > 0.0:
		_dip -= delta
		want = 0.0
	var k := 30.0 if on_limiter else (14.0 if want > engine_load else 9.0)
	engine_load = lerpf(engine_load, want, 1.0 - exp(-k * delta))
	boost = lerpf(boost, p_boost, 1.0 - exp(-12.0 * delta))
	_boost_hold = maxf(p_boost, _boost_hold - delta * 1.2)

	# Blow-off valve: the throttle snaps shut while there is boost.
	if _prev_throttle >= 0.45 and throttle < 0.25:
		_lift_t = 0.0
		if _boost_hold > BOV_MIN_BOOST and _bov_cool <= 0.0:
			_fire_bov(_boost_hold)
	_prev_throttle = throttle

	# Overrun pops and crackles (more right after a lift, more at high rpm), limiter bangs.
	if _pending_pop >= 0.0:
		_pending_pop -= delta
		if _pending_pop < 0.0:
			_fire_pop(0.75)
	if pop_rate > 0.0 and _pop_cool <= 0.0:
		var rate := 0.0
		if throttle < 0.15 and rpm > BACKFIRE_RPM:
			var hi := clampf((rpm - BACKFIRE_RPM) / (MAX_RPM - BACKFIRE_RPM), 0.0, 1.0)
			rate = lerpf(0.35, 2.6, hi) * (3.0 if _lift_t < 0.7 else 1.0)
		if on_limiter:
			rate = maxf(rate, 3.5)
		if _rng.randf() < rate * pop_rate * delta:
			_fire_pop(_rng.randf_range(0.6, 1.0))

	_mix(delta)


## Gear change: clunk, a short throttle dip (the layers lose load), sometimes an exhaust pop.
func shift(up: bool) -> void:
	if not _ready_ok:
		return
	_play("car/shift", -2.0 + _rng.randf_range(-1.0, 1.0), _rng.randf_range(0.94, 1.06))
	_dip = 0.11 if up else 0.06
	if up and rpm > 5000.0 and _rng.randf() < 0.55 * pop_rate:
		_pending_pop = _rng.randf_range(0.03, 0.08)
	elif not up and rpm > 4500.0 and _rng.randf() < 0.35 * pop_rate:
		_pending_pop = _rng.randf_range(0.05, 0.15)


## Nitrous: purge hiss on activation, rush loop while held.
func nitrous(active: bool) -> void:
	if not _ready_ok:
		return
	if active and not _nos_on:
		_play("car/nos_start", -1.0, _rng.randf_range(0.97, 1.03))
	_nos_on = active


func _fire_bov(strength: float) -> void:
	_bov_cool = 0.6
	# flutter (bov_2) a third of the time, otherwise one of the clean vents
	var s: String = BOV_SOUNDS[2] if _rng.randf() < 0.33 else BOV_SOUNDS[_rng.randi() % 2]
	_play(s, linear_to_db(lerpf(0.55, 1.0, clampf((strength - BOV_MIN_BOOST) * 2.0, 0.0, 1.0))),
		_rng.randf_range(0.93, 1.08))


func _fire_pop(strength: float) -> void:
	_pop_cool = _rng.randf_range(0.07, 0.28)
	# crackles (2, 3) are the common case, big bangs (0, 1) rarer
	var r := _rng.randf()
	var i := 3 if r < 0.4 else (2 if r < 0.7 else (1 if r < 0.88 else 0))
	_play(BACKFIRE_SOUNDS[i], linear_to_db(strength) - 3.0, _rng.randf_range(0.9, 1.12))


func _play(sound: String, vol_db: float, pitch: float) -> void:
	var s := SoundLib.stream(sound)
	if s == null or master <= 0.001 or _voices.is_empty():
		return
	var p: Node = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	p.set("stream", s)
	p.set("volume_db", vol_db + fx_gain_db + SoundLib.lin_db(master))
	p.set("pitch_scale", pitch)
	p.call("play")


func _mix(delta: float) -> void:
	var n := LAYER_RPM.size()
	var w := PackedFloat32Array()
	w.resize(n)
	if rpm <= LAYER_RPM[0]:
		w[0] = 1.0
	elif rpm >= LAYER_RPM[n - 1]:
		w[n - 1] = 1.0
	else:
		for i in n - 1:
			if rpm <= LAYER_RPM[i + 1]:
				var f := (rpm - LAYER_RPM[i]) / (LAYER_RPM[i + 1] - LAYER_RPM[i])
				w[i] = sqrt(1.0 - f)
				w[i + 1] = sqrt(f)
				break
	var rev := clampf((rpm - IDLE_RPM) / (MAX_RPM - IDLE_RPM), 0.0, 1.0)
	var body := master * db_to_linear(engine_gain_db) * (0.62 + 0.38 * rev)
	# Idle keeps a bit of the on-load layer (a steady idle, not overrun burble).
	var on_floor := lerpf(0.4, 0.12, clampf((rpm - 1200.0) / 1500.0, 0.0, 1.0))
	var on_g := lerpf(on_floor, 1.0, engine_load)
	var off_g := (1.0 - engine_load) * lerpf(0.85, 1.0, rev)
	for i in n:
		var p := rpm / LAYER_RPM[i]
		var a: LoopPlayer = _on[i]
		var b: LoopPlayer = _off[i]
		a.volume = body * on_g * w[i]
		b.volume = body * off_g * w[i]
		a.pitch = p
		b.pitch = p
		a.tick(delta)
		b.tick(delta)
	# Turbo whistle: rises with boost, quieter off throttle (boost bleeds down anyway).
	var bz := clampf(boost, 0.0, 1.0)
	_turbo.volume = master * db_to_linear(turbo_gain_db) * pow(bz, 1.4) * lerpf(0.35, 1.0, engine_load)
	_turbo.pitch = 0.55 + 0.75 * bz + 0.1 * rev
	_turbo.tick(delta)
	# Nitrous rush.
	_nos_vol = move_toward(_nos_vol, 1.0 if _nos_on else 0.0, delta / (0.15 if _nos_on else 0.3))
	_nos.volume = master * 0.85 * _nos_vol
	_nos.pitch = 0.95 + 0.12 * rev
	_nos.tick(delta)
