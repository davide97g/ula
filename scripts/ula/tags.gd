extends Node
## Taggable walls (data/tag_spots.json, tools/map/build_tags.py): a glowing spray can marks
## each one. Hold E on foot in front of it: the piece goes up stroke by stroke, the can hisses,
## and when it's done: +RISPETTO, +cash, saved for good. Seen by people = a bit of heat.

const DATA := "res://data/tag_spots.json"
const NEED := 2.6               ## seconds of spraying
const REACH := 2.8
const PIECES := ["tag_00", "tag_01", "tag_02", "tag_03", "tag_04", "tag_05", "tag_06", "tag_07",
	"tag_08", "tag_09", "tag_10", "tag_11", "piece_00", "piece_01", "piece_02", "piece_03"]

var game: Node3D
var spots: Array = []
var _nodes := {}                ## id -> Node3D (marker or finished piece)
var _active := {}               ## spot being sprayed
var _progress := 0.0
var _hiss: AudioStreamPlayer3D
var _t := 0.0
var _mats := {}


func start() -> void:
	if FileAccess.file_exists(DATA):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if d is Dictionary:
			spots = d.get("spots", [])
	_hiss = AudioStreamPlayer3D.new()
	_hiss.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	_hiss.volume_db = -6.0
	add_child(_hiss)
	var s: AudioStream = Sounds.stream("spray_loop")
	_hiss.stream = Sounds.loop_wav(s)


func debug_line() -> String:
	return "%d/%d" % [game.tags_done.size(), spots.size()]


func done_count() -> int:
	return game.tags_done.size()


func blips() -> Array:
	var out: Array = []
	for s: Dictionary in spots:
		out.append([Vector2(s.x, s.z), Color("#ffd23f") if game.tags_done.has(s.id) else Color("#ff2a6a"), "tag"])
	return out


func _piece_for(id: String) -> String:
	return PIECES[absi(hash(id)) % PIECES.size()]


func _mat(tex: String, unshaded := false) -> StandardMaterial3D:
	var k := tex + str(unshaded)
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	var p := "res://assets/graffiti/%s.png" % tex
	m.albedo_texture = load(p) if ResourceLoader.exists(p) else null
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	_mats[k] = m
	return m


func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	var pp: Vector3 = game.player_pos()
	if int(_t * 2.0) != int((_t - delta) * 2.0):
		for s: Dictionary in spots:
			var d := Vector2(s.x, s.z).distance_to(Vector2(pp.x, pp.z))
			if d < 160.0 and not _nodes.has(s.id) and game.ow.ready_at(Vector3(s.x, 0, s.z)):
				_nodes[s.id] = _build(s)
			elif d > 200.0 and _nodes.has(s.id):
				_nodes[s.id].queue_free()
				_nodes.erase(s.id)
	# bob the markers
	for id in _nodes:
		var mk: Node3D = _nodes[id].get_node_or_null("Marker")
		if mk:
			mk.position.y = 2.0 + sin(_t * 2.5 + hash(id) % 7) * 0.12
	_spray(delta)


func _frame(s: Dictionary) -> Transform3D:
	var n := Vector3(float(s.nx), 0, float(s.nz))
	var y: float = game.ow.height(float(s.x) + n.x, float(s.z) + n.z)
	return Transform3D(Basis.looking_at(-n, Vector3.UP), Vector3(float(s.x), y, float(s.z)) + n * 0.07)


func _build(s: Dictionary) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.global_transform = _frame(s)
	var w: float = float(s.w)
	var art := MeshInstance3D.new()
	art.name = "Art"
	var q := QuadMesh.new()
	q.size = Vector2(w, w * 0.5)
	art.mesh = q
	art.material_override = _mat(_piece_for(s.id))
	art.position = Vector3(0, 0.6 + w * 0.25, 0)
	root.add_child(art)
	if game.tags_done.has(s.id):
		return root
	art.visible = false
	# dashed outline where the piece will go + floating can
	var frame := MeshInstance3D.new()
	frame.name = "Frame"
	var fq := QuadMesh.new()
	fq.size = Vector2(w, w * 0.5)
	frame.mesh = fq
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(1.0, 0.16, 0.42, 0.18)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	frame.material_override = fm
	frame.position = art.position
	root.add_child(frame)
	var mk := MeshInstance3D.new()
	mk.name = "Marker"
	var mq := QuadMesh.new()
	mq.size = Vector2(0.7, 0.7)
	mk.mesh = mq
	mk.material_override = _mat("spot_marker", true)
	mk.position = Vector3(0, 2.0, 1.2)
	root.add_child(mk)
	return root


func prompt() -> String:
	if _active.is_empty():
		return ""
	if _progress > 0.0:
		return "TAGGANDO… %d%%" % int(_progress / NEED * 100.0)
	return "Tieni premuto E  ·  tagga il muro (%s)" % (str(_active.street) if str(_active.street) != "" else "Le Alte")


func _spray(delta: float) -> void:
	_active = {}
	if game.car != null:
		_stop()
		return
	var p: Vector3 = game.player.global_position
	for s: Dictionary in spots:
		if game.tags_done.has(s.id) or not _nodes.has(s.id):
			continue
		var front: Vector3 = _frame(s) * Vector3(0, 0, 1.3)
		if Vector2(front.x, front.z).distance_to(Vector2(p.x, p.z)) < REACH:
			_active = s
			break
	if _active.is_empty() or not Input.is_action_pressed("interact"):
		_stop()
		return
	var s := _active
	var node: Node3D = _nodes[s.id]
	if _progress == 0.0:
		Sounds.play3d("spray_rattle", p, -4.0)
		if game.sys("police"):
			game.sys("police").crime("tag_seen", p)
	_progress += delta
	game.player.spraying = true
	game.player.face(-Vector3(float(s.nx), 0, float(s.nz)))
	if _hiss.stream and not _hiss.playing:
		_hiss.global_position = p + Vector3.UP * 1.5
		_hiss.play()
	var art: MeshInstance3D = node.get_node("Art")
	art.visible = true
	art.transparency = 1.0 - clampf(_progress / NEED, 0.0, 1.0)
	if _progress >= NEED:
		_finish(s, node)


func _stop() -> void:
	if _progress > 0.0 and not _active.is_empty() and _nodes.has(_active.id):
		var art: MeshInstance3D = _nodes[_active.id].get_node("Art")
		if not game.tags_done.has(_active.id):
			art.visible = false
	_progress = 0.0
	if game.player:
		game.player.spraying = false
	if _hiss.playing:
		_hiss.stop()


func _finish(s: Dictionary, node: Node3D) -> void:
	game.tags_done[s.id] = true
	_progress = 0.0
	game.player.spraying = false
	_hiss.stop()
	(node.get_node("Art") as MeshInstance3D).transparency = 0.0
	for n in ["Frame", "Marker"]:
		var c := node.get_node_or_null(n)
		if c:
			c.queue_free()
	Sounds.play("respect")
	var n: int = game.tags_done.size()
	game.add_respect(10, "Tag %d/%d" % [n, spots.size()])
	game.add_money(25, "")
	if n == spots.size():
		game.notify.emit("RE DELLE ALTE|Hai taggato tutti i muri del quartiere.", "big")
		game.add_respect(200, "Tutti i muri")
	elif n % 10 == 0:
		game.notify.emit("%d TAG|Il quartiere parla di te." % n, "big")
