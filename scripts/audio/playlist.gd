extends AudioStreamPlayer
## Garage music from the player's own files: every .mp3 / .ogg / .wav in
## ~/Music/NeonRun (created on first run) and user://music, shuffled, one after the other.
## No files there: falls back to the built-in garage loop. "." skips (when the radio is off).
## Nothing is bundled or downloaded: the folder is yours to fill.

const Sfx := preload("res://scripts/audio/sfx.gd")
const SoundLib := preload("res://scripts/audio/sound_lib.gd")
const EXTS := ["mp3", "ogg", "wav"]

signal track_changed(title: String)

var files: PackedStringArray = []
var title := ""
var _order: Array[int] = []
var _pos := -1
var _fallback: AudioStream
var _active := false


func _ready() -> void:
	bus = SoundLib.BUS_MUSIC
	volume_db = -4.0
	_fallback = Sfx.music_stream("garage_loop")
	finished.connect(_on_finished)
	rescan()


static func music_dir() -> String:
	var custom := str(Game.settings.get("music_dir", ""))
	if custom != "":
		return custom
	var base := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
	if base == "":
		base = OS.get_environment("HOME") + "/Music"
	return base.path_join("NeonRun")


func rescan() -> void:
	files.clear()
	var dirs: Array[String] = [music_dir(), ProjectSettings.globalize_path("user://music")]
	DirAccess.make_dir_recursive_absolute(dirs[0])
	for d in dirs:
		var da := DirAccess.open(d)
		if da == null:
			continue
		for f in da.get_files():
			if f.get_extension().to_lower() in EXTS and not f.begins_with("."):
				files.append(d.path_join(f))
	_order.clear()
	for i in files.size():
		_order.append(i)
	_order.shuffle()
	_pos = -1


## Start (or resume) garage music.
func start() -> void:
	if _active and playing:
		return
	_active = true
	if stream_paused:
		stream_paused = false
		return
	next()


func halt() -> void:
	_active = false
	stop()


func next() -> void:
	if files.is_empty():
		stream = _fallback
		title = ""
		play()
		return
	# Try each file once; skip unreadable ones.
	for _i in files.size():
		_pos = (_pos + 1) % _order.size()
		if _pos == 0 and _order.size() > 2:
			_order.shuffle()
		var path := files[_order[_pos]]
		var s := _load(path)
		if s != null:
			stream = s
			title = path.get_file().get_basename()
			play()
			track_changed.emit(title)
			return
	stream = _fallback
	title = ""
	play()


func _on_finished() -> void:
	if _active and not files.is_empty():
		next()


static func _load(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null
