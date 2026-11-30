extends RefCounted
## Fire-and-forget sound helpers on top of sound_lib.gd.
##
##   Sfx.ui("move")                                   # menu tick on the UI bus
##   Sfx.oneshot_3d(self, "impact_0", hit_pos, -3.0)   # "car/" is the default group
##   Sfx.oneshot_3d(self, Sfx.pick("car/backfire", 4), pos)
##   music_player.stream = Sfx.music_stream("garage_loop")

const SoundLib := preload("res://scripts/audio/sound_lib.gd")


## Plays res://assets/audio/ui/<name> (or "<group>/<name>") non-positionally on the UI bus.
## The player lives on the tree root, so it survives the menu/scene that triggered it.
static func ui(name: String, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer:
	var s := SoundLib.stream(name if "/" in name else "ui/" + name)
	var tree := Engine.get_main_loop() as SceneTree
	if s == null or tree == null or tree.root == null:
		return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = SoundLib.BUS_UI
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.autoplay = true          # plays as soon as it is inside the tree
	p.finished.connect(p.queue_free)
	tree.root.add_child(p)
	return p


## 3D one-shot at `pos` under `parent` (Effects bus, frees itself). `name` without a group
## means "car/<name>".
static func oneshot_3d(parent: Node, name: String, pos: Vector3, vol_db := 0.0,
		pitch := 1.0) -> AudioStreamPlayer3D:
	return SoundLib.oneshot_3d(parent, name if "/" in name else "car/" + name, pos, vol_db, pitch,
		SoundLib.BUS_FX)


## "car/impact", 3 -> "car/impact_0".."car/impact_2" at random.
static func pick(base: String, count: int) -> String:
	return "%s_%d" % [base, randi() % maxi(count, 1)]


## Music track (res://assets/audio/music/<name>.ogg) set to loop. OGG music files carry no
## duplicated tail (unlike the WAV loops) and loop natively and seamlessly.
static func music_stream(name: String) -> AudioStream:
	var s := SoundLib.stream(name if "/" in name else "music/" + name)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamWAV:
		s = SoundLib.loop_stream(name if "/" in name else "music/" + name)
	return s
