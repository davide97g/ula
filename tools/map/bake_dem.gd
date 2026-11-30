extends SceneTree
## Fetch the relief (Terrarium PNG tiles, scripts/geo/osm_elev.gd) for every baked map tile and
## copy it into data/dem/<z>_<x>_<y>.bin, so the game never downloads it (web build).
##   godot --headless --path . -s tools/map/bake_dem.gd

const Elev := preload("res://scripts/geo/osm_elev.gd")
const OsmTiles := preload("res://scripts/geo/osm_tiles.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var man: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/map/manifest.json"))
	var e := Elev.new()
	e.setup(float(man.center.lat), float(man.center.lon), OsmTiles.SIZE)
	root.add_child(e)
	var all := Rect2()
	var first := true
	for k: String in man.tiles:
		var r := OsmTiles.rect_of(OsmTiles.parse_key(k))
		all = r if first else all.merge(r)
		first = false
	# Near zoom only where tiles are, far zoom over the whole corridor + the far ring.
	for k: String in man.tiles:
		var r := OsmTiles.rect_of(OsmTiles.parse_key(k))
		await e.ensure(r.grow(OsmTiles.SIZE * 0.5), Rect2())
	await e.ensure(Rect2(), all.grow(OsmTiles.SIZE * 10))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data/dem"))
	var n := 0
	for f in DirAccess.get_files_at(e.cache_dir):
		var parts := f.get_basename().split("_")
		if parts.size() != 3:
			continue
		var k := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		if not e._imgs.has(k) or e._imgs[k] == null:
			continue
		var bytes := FileAccess.get_file_as_bytes(e.cache_dir.path_join(f))
		var w := FileAccess.open("res://data/dem/%s.bin" % f.get_basename(), FileAccess.WRITE)
		w.store_buffer(bytes)
		w.close()
		n += 1
	print("bake_dem: %d tiles, stats %s" % [n, e.stats])
	quit(0)
