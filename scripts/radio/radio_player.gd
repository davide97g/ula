extends Node
## Radio listener: plays the shared track at the shared position.
##
## Web: one HTMLAudioElement driven through JavaScriptBridge (window.ciamRadio, injected once).
## Seeks to (server_now - startedAt) and re-seeks when the drift exceeds 0.35 s; an autoplay
## block shows "Tocca per ascoltare" and the next pointer/key event anywhere on the page
## retries play() from inside that gesture (JS listener, not GDScript, so it counts).
## Desktop: Godot can't decode AAC/M4A, so each track is transcoded once to MP3 by a local
## ffmpeg (background process, cached in user://radio_cache) and played by an
## AudioStreamPlayer on the Music bus, kept within 0.35 s of the shared server time.
## No ffmpeg (or headless): the timeline still runs on server time with status UNSUPPORTED.
## `update(server_now_ms)` is called every frame by the controller.

enum Status { IDLE, LOADING, STARTING, PLAYING, BUFFERING, BLOCKED, ERROR, ENDED, UNSUPPORTED }

const DRIFT_MAX := 0.35
const RESEEK_COOLDOWN := 1.5
const ERROR_RETRY := 4.0
const MAX_RETRIES := 3
const RATE_DEADBAND := 0.03

var status := Status.IDLE
var track := {}
var started_at := 0.0
var loading := false
## Best estimate of where the music is (s): the audio clock when it plays, else server time.
var position := 0.0
var target := 0.0
var drift := 0.0
var volume := 0.8
var muted := false
var seeks := 0
## Test aid (?testmute=1): element volume forced to 0 but not `muted`, so autoplay rules and
## currentTime behave exactly as with sound.
var force_silent := false

var _web := OS.has_feature("web")
var _js_ok := false
var _src := ""
var _last_seek := -100.0
var _err_retries := 0
var _err_at := -1.0
var _rate := 1.0
# --- desktop (ffmpeg) ---
const CACHE_DIR := "user://radio_cache"
const CACHE_KEEP := 40
var _ffmpeg := ""
var _native: AudioStreamPlayer
var _proc := -1                 ## ffmpeg pid while transcoding
var _proc_id := ""              ## track id being transcoded
var _part := ""                 ## absolute path of the file ffmpeg writes
var _loaded_id := ""            ## track id loaded in _native
var _native_tries := 0
var _native_err := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _web:
		_js_ok = _inject()
	elif DisplayServer.get_name() != "headless":
		_ffmpeg = _find_ffmpeg()
		if _ffmpeg != "":
			_native = AudioStreamPlayer.new()
			_native.name = "RadioAudio"
			_native.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
			add_child(_native)
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
			_apply_volume()


func is_native_audio() -> bool:
	return _native != null


func is_web_audio() -> bool:
	return _web and _js_ok


func set_state(state: Dictionary) -> void:
	var t: Dictionary = state.get("track", {}) if state.get("on", false) else {}
	loading = bool(state.get("loading", false))
	if t.is_empty():
		stop()
		return
	var new_track := str(t.get("id", "")) != str(track.get("id", "")) or float(state.get("startedAt", 0)) != started_at
	track = t
	started_at = float(state.get("startedAt", 0))
	if new_track:
		_err_retries = 0
		_err_at = -1.0
		_last_seek = -100.0
		if is_web_audio():
			_js("ciamRadio.load(%s)" % JSON.stringify(str(t.get("audioUrl", ""))))
			_src = str(t.get("audioUrl", ""))
			_apply_volume()
		elif is_native_audio():
			_native_tries = 0
			_native_err = false
			_native.stop()
			_loaded_id = ""
			_native_fetch()


func stop() -> void:
	track = {}
	started_at = 0.0
	status = Status.IDLE
	position = 0.0
	if is_web_audio() and _src != "":
		_js("ciamRadio.stop()")
	_src = ""
	if is_native_audio():
		_native.stop()
		_loaded_id = ""
		_kill_proc()


func set_volume(v: float, mute: bool) -> void:
	volume = clampf(v, 0.0, 1.0)
	muted = mute
	_apply_volume()


func duration() -> float:
	return float(track.get("durationMs", 0)) / 1000.0


func update(server_now_ms: float) -> void:
	if track.is_empty():
		status = Status.IDLE
		return
	var dur := duration()
	target = (server_now_ms - started_at) / 1000.0
	if is_native_audio():
		_native_update(dur)
		return
	if not is_web_audio():
		status = Status.UNSUPPORTED if target >= 0.0 else Status.STARTING
		if loading or target >= dur:
			status = Status.ENDED if not loading else Status.LOADING
		position = clampf(target, 0.0, dur)
		return
	var snap := _snap()
	if snap.is_empty():
		return
	var ct: float = snap.t
	var now := Time.get_ticks_msec() / 1000.0
	if loading or target >= dur - 0.05:
		if not snap.paused or snap.want:
			_js("ciamRadio.pause()")
		status = Status.LOADING if loading else Status.ENDED
		position = clampf(target, 0.0, dur)
		return
	if snap.err != "":
		status = Status.ERROR
		position = clampf(target, 0.0, dur)
		if _err_at < 0.0:
			_err_at = now
		elif now - _err_at > ERROR_RETRY and _err_retries < MAX_RETRIES:
			_err_retries += 1
			_err_at = -1.0
			_js("ciamRadio.reload()")
		return
	if target < 0.0:
		# Track starts in a moment: park at 0, buffered and paused.
		if not snap.paused or snap.want:
			_js("ciamRadio.pause()")
		if absf(ct) > 0.05 and not snap.seeking:
			_seek(0.0)
		status = Status.STARTING if snap.ready >= 3 else Status.LOADING
		position = 0.0
		return
	if snap.blocked:
		# Keep the element near the right spot so the unlocking tap starts in sync.
		if absf(ct - target) > 1.0 and not snap.seeking and now - _last_seek > RESEEK_COOLDOWN:
			_seek(target + 0.3)
		status = Status.BLOCKED
		position = target
		return
	if snap.paused:
		_set_rate(1.0)
		if not snap.want:
			if absf(ct - target) > DRIFT_MAX:
				_seek(target + (snap.lat if target > 0.5 else 0.0))
			_js("ciamRadio.play()")
		status = Status.LOADING
		position = target
		return
	drift = ct - target
	var waiting: bool = snap.ev == "waiting" or snap.seeking or snap.ready < 3
	status = Status.BUFFERING if waiting else Status.PLAYING
	var limit := DRIFT_MAX if not waiting else 3.0
	if absf(drift) > limit and not snap.seeking and now - _last_seek > RESEEK_COOLDOWN:
		_set_rate(1.0)
		_seek(minf(target + clampf(snap.lat, 0.05, 0.6), dur - 0.1))
	elif not waiting:
		# Small drift: nudge the playback rate (±4 %, pitch preserved) instead of jumping.
		var r := 1.0
		if absf(drift) > RATE_DEADBAND:
			r = 1.0 - clampf(drift * 0.25, -0.04, 0.04)
		elif absf(drift) < RATE_DEADBAND * 0.4:
			r = 1.0
		else:
			r = _rate
		_set_rate(r)
	position = ct if not waiting else clampf(target, 0.0, dur)


func _set_rate(r: float) -> void:
	if absf(r - _rate) > 0.002:
		_rate = r
		_js("ciamRadio.a.playbackRate = %f" % r)


func _seek(t: float) -> void:
	_last_seek = Time.get_ticks_msec() / 1000.0
	seeks += 1
	_js("ciamRadio.seek(%f)" % maxf(t, 0.0))


func _apply_volume() -> void:
	if is_native_audio():
		var v := 0.0 if (force_silent or muted) else volume * volume
		_native.volume_db = linear_to_db(maxf(v, 0.0001))
	if is_web_audio():
		# Perceptual curve: the slider feels linear.
		var v := 0.0 if force_silent else volume * volume
		_js("ciamRadio.vol(%f, %s)" % [v, "true" if muted else "false"])


func _snap() -> Dictionary:
	var s: Variant = JavaScriptBridge.eval("ciamRadio.snap()", true)
	if typeof(s) != TYPE_STRING:
		return {}
	var p := str(s).split("|")
	if p.size() < 10:
		return {}
	return {
		"t": p[0].to_float(), "paused": p[1] == "1", "ready": p[2].to_int(), "blocked": p[3] == "1",
		"ev": p[4], "err": p[5], "seeking": p[6] == "1", "lat": p[7].to_float(), "want": p[8] == "1",
		"dur": p[9].to_float(),
	}


func _js(code: String) -> void:
	JavaScriptBridge.eval(code, true)


func _inject() -> bool:
	var js := """
(function(){
  if (window.ciamRadio) return true;
  const a = document.createElement('audio');
  a.preload = 'auto';
  a.preservesPitch = true;
  const s = {ev: 'idle', blocked: false, err: '', want: false, lat: 0.25, seekT0: 0, src: ''};
  a.addEventListener('waiting', () => { s.ev = 'waiting'; });
  a.addEventListener('playing', () => {
    s.ev = 'playing'; s.blocked = false;
    if (s.seekT0) { s.lat = Math.min(2, Math.max(0.05, (performance.now() - s.seekT0) / 1000)); s.seekT0 = 0; }
  });
  a.addEventListener('canplay', () => { if (s.ev === 'loading') s.ev = 'canplay'; });
  a.addEventListener('pause', () => { if (s.ev !== 'error') s.ev = 'paused'; });
  a.addEventListener('error', () => {
    if (!s.src) return;
    s.err = a.error ? ('media error ' + a.error.code) : 'error'; s.ev = 'error';
  });
  function play() {
    s.want = true;
    const p = a.play();
    if (p && p.then) p.then(() => { s.blocked = false; }).catch(e => {
      if (e && e.name === 'NotAllowedError') { s.blocked = true; }
      else if (e && e.name !== 'AbortError') { s.err = String(e); }
      s.want = s.blocked;
    });
  }
  // Autoplay unlock: retry from inside the next real gesture.
  const unlock = () => { if (s.blocked && s.src) play(); };
  ['pointerdown', 'keydown', 'touchend'].forEach(t => document.addEventListener(t, unlock, true));
  window.ciamRadio = {
    a, s,
    load(src) {
      if (s.src === src) return;
      s.src = src; s.err = ''; s.ev = 'loading'; s.want = false;
      a.src = src; a.load();
    },
    reload() { const src = s.src; s.src = ''; this.load(src); },
    play,
    pause() { s.want = false; a.pause(); },
    seek(t) { try { a.currentTime = t; s.seekT0 = performance.now(); } catch (e) {} },
    vol(v, m) { a.volume = v; a.muted = m; },
    stop() { s.want = false; s.src = ''; s.err = ''; s.ev = 'idle'; s.blocked = false; a.pause(); a.removeAttribute('src'); a.load(); },
    snap() {
      return [a.currentTime, a.paused ? 1 : 0, a.readyState, s.blocked ? 1 : 0, s.ev, s.err.replace(/[|]/g, '/'),
              a.seeking ? 1 : 0, s.lat, s.want ? 1 : 0, isFinite(a.duration) ? a.duration : 0].join('|');
    }
  };
  return true;
})()
"""
	JavaScriptBridge.eval(js, true)
	return str(JavaScriptBridge.eval("typeof window.ciamRadio", true)) == "object"


# --- desktop playback (ffmpeg transcode + AudioStreamPlayer) -----------------------------

static func _find_ffmpeg() -> String:
	for p in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]:
		if FileAccess.file_exists(p):
			return p
	var out: Array = []
	if OS.execute("/bin/sh", ["-lc", "command -v ffmpeg"], out) == 0 and out.size() > 0:
		var p2 := str(out[0]).strip_edges()
		if p2 != "" and FileAccess.file_exists(p2):
			return p2
	return ""


func _cache_path(id: String) -> String:
	var safe := id.validate_filename().replace(" ", "_")
	return ProjectSettings.globalize_path(CACHE_DIR).path_join(safe + ".mp3")


## Start (or reuse) the MP3 for the current track.
func _native_fetch() -> void:
	var id := str(track.get("id", ""))
	var url := str(track.get("audioUrl", ""))
	if id == "" or url == "":
		_native_err = true
		return
	if FileAccess.file_exists(_cache_path(id)):
		return
	if _proc_id == id and _proc >= 0 and OS.is_process_running(_proc):
		return
	_kill_proc()
	_part = _cache_path(id).get_basename() + ".part.mp3"
	DirAccess.remove_absolute(_part)
	_proc = OS.create_process(_ffmpeg, ["-nostdin", "-loglevel", "error", "-y", "-i", url, "-vn",
		"-ac", "2", "-ar", "44100", "-c:a", "libmp3lame", "-b:a", "192k", _part])
	_proc_id = id
	if _proc < 0:
		_native_err = true


func _kill_proc() -> void:
	if _proc >= 0 and OS.is_process_running(_proc):
		OS.kill(_proc)
	if _proc >= 0 and _part != "":
		DirAccess.remove_absolute(_part)
	_proc = -1
	_proc_id = ""


func _native_update(dur: float) -> void:
	var id := str(track.get("id", ""))
	position = clampf(target, 0.0, dur)
	if loading or target >= dur - 0.05:
		if _native.playing:
			_native.stop()
		status = Status.LOADING if loading else Status.ENDED
		return
	# Transcode finished?
	if _proc >= 0 and not OS.is_process_running(_proc):
		var ok := FileAccess.file_exists(_part) and FileAccess.get_file_as_bytes(_part).size() > 4096
		var done_id := _proc_id
		_proc = -1
		_proc_id = ""
		if ok:
			DirAccess.rename_absolute(_part, _cache_path(done_id))
			_prune_cache()
		else:
			DirAccess.remove_absolute(_part)
			if done_id == id:
				_native_tries += 1
				if _native_tries < MAX_RETRIES:
					_native_fetch()
				else:
					_native_err = true
	if _native_err:
		status = Status.ERROR
		return
	if _loaded_id != id:
		var path := _cache_path(id)
		if not FileAccess.file_exists(path):
			if _proc < 0:
				_native_fetch()
			status = Status.LOADING
			return
		var st := AudioStreamMP3.load_from_file(path)
		if st == null:
			DirAccess.remove_absolute(path)
			_native_err = true
			status = Status.ERROR
			return
		_native.stream = st
		_loaded_id = id
	if target < 0.0:
		status = Status.STARTING
		if _native.playing:
			_native.stop()
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not _native.playing:
		_native.play(minf(target, dur - 0.1))
		_last_seek = now
		status = Status.PLAYING
		return
	var ct := _native.get_playback_position() + AudioServer.get_time_since_last_mix()
	drift = ct - target
	if absf(drift) > DRIFT_MAX and now - _last_seek > RESEEK_COOLDOWN:
		_native.seek(minf(target, dur - 0.1))
		_last_seek = now
		seeks += 1
	status = Status.PLAYING
	position = ct


## Keep the newest CACHE_KEEP transcodes.
func _prune_cache() -> void:
	var dir := ProjectSettings.globalize_path(CACHE_DIR)
	var da := DirAccess.open(dir)
	if da == null:
		return
	var files: Array = []
	for f in da.get_files():
		if f.ends_with(".mp3") and not f.ends_with(".part.mp3"):
			files.append([FileAccess.get_modified_time(dir.path_join(f)), f])
	if files.size() <= CACHE_KEEP:
		return
	files.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in range(CACHE_KEEP, files.size()):
		DirAccess.remove_absolute(dir.path_join(files[i][1]))


func _exit_tree() -> void:
	_kill_proc()
