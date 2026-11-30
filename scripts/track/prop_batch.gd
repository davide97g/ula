extends RefCounted
## Batches repeated props into MultiMeshInstance3D nodes, split into spatial cells so
## frustum culling and visibility ranges still work. One draw call per (kind, cell).
## Per-instance colour (COLOR in shaders) and custom data (INSTANCE_CUSTOM) supported.

const CELL := 220.0

var _kinds := {}          ## kind -> {mesh, mat, range, shadow}
var _items := {}          ## "kind|cell" -> [kind, Array[Transform3D], Array[Color], Array[Color]]
## Every placed prop, kept after flush for asset-swap passes: kind -> Array of Transform3D.
var records := {}


func define(kind: String, mesh: Mesh, mat: Material, vis_range := 400.0, shadow := false) -> void:
	_kinds[kind] = {"mesh": mesh, "mat": mat, "range": vis_range, "shadow": shadow}


func has(kind: String) -> bool:
	return _kinds.has(kind)


func add(kind: String, xf: Transform3D, col := Color.WHITE, custom := Color(0, 0, 0, 0)) -> void:
	# far-seen kinds (aircraft lights, bridge dots) batch in bigger cells: fewer draw calls
	var cell := clampf(float(_kinds[kind]["range"]) * 0.35, CELL, 900.0)
	var c := Vector2i(floori(xf.origin.x / cell), floori(xf.origin.z / cell))
	var key := "%s|%d|%d" % [kind, c.x, c.y]
	if not _items.has(key):
		_items[key] = [kind, [], [], []]
	var it: Array = _items[key]
	if not records.has(kind):
		records[kind] = []
	records[kind].append(xf)
	it[1].append(xf)
	it[2].append(col)
	it[3].append(custom)


func count() -> int:
	var n := 0
	for k in _items:
		n += (_items[k][1] as Array).size()
	return n


func flush(parent: Node3D) -> void:
	for key in _items:
		var it: Array = _items[key]
		var def: Dictionary = _kinds[it[0]]
		var xfs: Array = it[1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = def["mesh"]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
			mm.set_instance_color(i, it[2][i])
			mm.set_instance_custom_data(i, it[3][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "mm_" + str(it[0])
		mmi.set_meta("cat", "pb_" + str(it[0]))
		mmi.multimesh = mm
		mmi.material_override = def["mat"]
		if not def["shadow"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var r: float = def["range"]
		if r > 0.0:
			mmi.visibility_range_end = r
			mmi.visibility_range_end_margin = 30.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		parent.add_child(mmi)
	_items.clear()
