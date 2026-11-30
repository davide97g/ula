extends RefCounted
## Blender city kit loader (docs/world-assets.md): buildings, rooftop pieces, street props and
## parked vehicles, cached statically across track builds.
##
## Buildings are re-packed at load into three surfaces that share city-wide materials:
##   0 solid  (Facade/FacadeAlt/Concrete/Cladding/Trim/Metal/Roof/RoofTile/Shutter/Awning/
##             Reflector...) -> assets/world/shaders/facade.gdshader, class id in UV2.x
##   1 glass  (WindowGlass, ShopGlass = UV2.x negative) -> window_glass.gdshader
##   2 emit   (SignPanel UV2 = size, Emissive UV2 = (-1, 0), LightRed UV2 = (-2, 0))
##            -> kit_emissive.gdshader
## Per-instance data travels in the MultiMesh (see Batch): COLOR = (tint.rgb, lit ratio),
## CUSTOM = (seed 0..1, sign mode, hue 0..1, flags). LOD0 / LOD1 switch per instance in the
## vertex shader (instance uniforms lod_mode / lod_dist on each MultiMeshInstance3D), so one
## MultiMesh can hold instances on both sides of the switch distance.
##
## Props keep their imported surfaces; `Paint` takes the MultiMesh instance colour,
## `SignPanel` gets the kit sign shader (CUSTOM = (seed, style, hue, 0)), `LightRed` blinks.

const FACADE := preload("res://assets/world/shaders/facade.gdshader")
const GLASS := preload("res://assets/world/shaders/window_glass.gdshader")
const KIT_EMIT := preload("res://assets/world/shaders/kit_emissive.gdshader")
const BLINK := preload("res://shaders/blink.gdshader")
const KIT_PROP := preload("res://shaders/kit_prop.gdshader")
const KIT_PAINT := preload("res://shaders/kit_paint.gdshader")
const BLD := "res://assets/world/buildings/%s.glb"
const PROP := "res://assets/world/props/%s.glb"
const VEH := "res://assets/traffic/%s/%s.glb"

const SOLID_CLASS := {"Facade": 1, "FacadeAlt": 2, "Concrete": 3, "Cladding": 4, "Trim": 5, "Metal": 6,
	"Roof": 7, "RoofTile": 8, "Shutter": 9, "Awning": 10, "Reflector": 11}

## Sign modes (CUSTOM.y) understood by kit_emissive.gdshader.
const SIGN_GLYPHS := 0.0      ## procedural glyph signs (lightbox / neon / LED per panel)
const SIGN_LIGHTBOX := 1.0    ## plain lit lightbox (dark Label3D text on top)
const SIGN_DARK := 2.0        ## dark backing with a neon rim (neon Label3D on top)
const SIGN_GREEN := 3.0       ## expressway direction board (white labels on top)
const SIGN_BLUE := 4.0        ## city road sign
const SIGN_LED := 5.0         ## animated LED screen

static var _scenes := {}
static var _cache := {}
static var _mats := {}


# --------------------------------------------------------------------------------------
# Scene introspection
# --------------------------------------------------------------------------------------

## {meshes: name -> Mesh, xf: name -> Transform3D (relative to the scene root), extras: name -> Dictionary}
static func scene_info(path: String) -> Dictionary:
	if _scenes.has(path):
		return _scenes[path]
	var info := {"meshes": {}, "xf": {}, "extras": {}}
	var ps: PackedScene = load(path) if ResourceLoader.exists(path) else null
	if ps == null:
		push_error("kit: missing %s" % path)
		_scenes[path] = info
		return info
	var root := ps.instantiate()
	_walk(root, Transform3D(), info)
	root.free()
	_scenes[path] = info
	return info


static func _walk(n: Node, xf: Transform3D, info: Dictionary) -> void:
	for c in n.get_children():
		var cx := xf
		if c is Node3D:
			cx = xf * (c as Node3D).transform
		var nm := str(c.name)
		info["xf"][nm] = cx
		if c is MeshInstance3D:
			info["meshes"][nm] = (c as MeshInstance3D).mesh
		if c.has_meta("extras"):
			info["extras"][nm] = c.get_meta("extras")
		_walk(c, cx, info)


static func anchors(info: Dictionary, prefix: String) -> Array:
	var out := []
	for nm in info["xf"]:
		if str(nm).begins_with(prefix) and not info["meshes"].has(nm):
			out.append([nm, info["xf"][nm], info["extras"].get(nm, {})])
	out.sort_custom(func(a, c) -> bool: return str(a[0]) < str(c[0]))
	return out


# --------------------------------------------------------------------------------------
# Materials
# --------------------------------------------------------------------------------------

static func facade_mat() -> ShaderMaterial:
	if not _mats.has("facade"):
		var m := ShaderMaterial.new()
		m.shader = FACADE
		_mats["facade"] = m
	return _mats["facade"]


static func glass_mat() -> ShaderMaterial:
	if not _mats.has("glass"):
		var m := ShaderMaterial.new()
		m.shader = GLASS
		_mats["glass"] = m
	return _mats["glass"]


static func emit_mat() -> ShaderMaterial:
	if not _mats.has("emit"):
		var m := ShaderMaterial.new()
		m.shader = KIT_EMIT
		_mats["emit"] = m
	return _mats["emit"]


static func _blink_red() -> ShaderMaterial:
	if not _mats.has("blink_red"):
		var m := ShaderMaterial.new()
		m.shader = BLINK
		m.set_shader_parameter("color", Color(1.0, 0.05, 0.03))
		m.set_shader_parameter("rate", 0.55)
		m.set_shader_parameter("duty", 0.45)
		m.set_shader_parameter("energy", 8.0)
		_mats["blink_red"] = m
	return _mats["blink_red"]


static func _blink_amber() -> ShaderMaterial:
	if not _mats.has("blink_amber"):
		var m := ShaderMaterial.new()
		m.shader = BLINK
		m.set_shader_parameter("color", Color(1.0, 0.55, 0.05))
		m.set_shader_parameter("rate", 1.1)
		m.set_shader_parameter("duty", 0.5)
		m.set_shader_parameter("energy", 7.0)
		_mats["blink_amber"] = m
	return _mats["blink_amber"]


# --------------------------------------------------------------------------------------
# Buildings
# --------------------------------------------------------------------------------------

## {lod0, lod1 (ArrayMesh, 3 kit surfaces), info, fw, fd, h, bmin, bmax (Vector3), anchors: Array of
## [name, Transform3D, extras]} for a building id or a rooftop template ("rt_*").
static func building(id: String) -> Dictionary:
	var key := "bld:" + id
	if _cache.has(key):
		return _cache[key]
	var rooftop := id.begins_with("rt_")
	var info := scene_info(BLD % ("rooftop_kit" if rooftop else id))
	var d := {"id": id, "lod0": null, "lod1": null}
	var src: Mesh = info["meshes"].get(id)
	if src == null:
		push_error("kit: building mesh %s not found" % id)
		_cache[key] = d
		return d
	d["lod0"] = _merge_kit(src)
	var l1: Mesh = info["meshes"].get(id + "_lod1")
	d["lod1"] = _merge_kit(l1) if l1 else d["lod0"]
	var ex: Dictionary = info["extras"].get(id, {})
	var aabb: AABB = src.get_aabb()
	d["bmin"] = aabb.position
	d["bmax"] = aabb.end
	d["fw"] = float(ex.get("footprint_w", aabb.size.x))
	d["fd"] = float(ex.get("footprint_d", aabb.size.z))
	d["h"] = float(ex.get("height", aabb.size.y))
	var an := []
	for nm in info["xf"]:
		if info["meshes"].has(nm):
			continue
		var s := str(nm)
		if rooftop and not s.begins_with(id + "__"):
			continue
		an.append([s.trim_prefix(id + "__") if rooftop else s, info["xf"][nm], info["extras"].get(nm, {})])
	d["anchors"] = an
	_cache[key] = d
	return d


static func building_anchors(d: Dictionary, prefix: String) -> Array:
	var out := []
	for a in d.get("anchors", []):
		if str(a[0]).begins_with(prefix):
			out.append(a)
	return out


## Re-pack a kit mesh into [solid, glass, emit] surfaces (see header).
static func _merge_kit(src: Mesh) -> ArrayMesh:
	var groups := [_acc(), _acc(), _acc()]
	for s in src.get_surface_count():
		var mat := src.surface_get_material(s)
		var nm := mat.resource_name if mat else ""
		var arr := src.surface_get_arrays(s)
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var uv2 := PackedVector2Array()
		var g := 0
		if nm == "WindowGlass" or nm == "ShopGlass":
			g = 1
			uv2 = arr[Mesh.ARRAY_TEX_UV2] if arr[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
			if uv2.size() != n:
				uv2.resize(n)
				uv2.fill(Vector2(1.5, 3.0))
			if nm == "ShopGlass":
				for k in n:
					uv2[k] = Vector2(-absf(uv2[k].x), uv2[k].y)
		elif nm == "SignPanel" or nm == "Emissive" or nm == "LightRed":
			g = 2
			if nm == "SignPanel":
				uv2 = arr[Mesh.ARRAY_TEX_UV2] if arr[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
				if uv2.size() != n:
					uv2.resize(n)
					uv2.fill(Vector2(2.0, 1.0))
			else:
				uv2.resize(n)
				uv2.fill(Vector2(-1.0 if nm == "Emissive" else -2.0, 0.0))
		else:
			uv2.resize(n)
			uv2.fill(Vector2(float(SOLID_CLASS.get(nm, 0)), 0.0))
		_append(groups[g], arr, uv2)
	var out := ArrayMesh.new()
	var mats := [facade_mat(), glass_mat(), emit_mat()]
	for g in 3:
		if _commit(out, groups[g]):
			out.surface_set_material(out.get_surface_count() - 1, mats[g])
	return out


static func _acc() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "t": PackedFloat32Array(), "uv": PackedVector2Array(),
		"uv2": PackedVector2Array(), "i": PackedInt32Array(), "tan_ok": true}


static func _append(g: Dictionary, arr: Array, uv2: PackedVector2Array) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n := v.size()
	var base: int = (g["v"] as PackedVector3Array).size()
	(g["v"] as PackedVector3Array).append_array(v)
	var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	if nr.size() != n:
		nr.resize(n)
		nr.fill(Vector3.UP)
	(g["n"] as PackedVector3Array).append_array(nr)
	var tg: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT] if arr[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	if tg.size() != n * 4:
		g["tan_ok"] = false
	else:
		(g["t"] as PackedFloat32Array).append_array(tg)
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	if uv.size() != n:
		uv.resize(n)
	(g["uv"] as PackedVector2Array).append_array(uv)
	(g["uv2"] as PackedVector2Array).append_array(uv2)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		idx.resize(n)
		for k in n:
			idx[k] = k
	if base > 0:
		for k in idx.size():
			idx[k] += base
	(g["i"] as PackedInt32Array).append_array(idx)


static func _commit(out: ArrayMesh, g: Dictionary) -> bool:
	var v: PackedVector3Array = g["v"]
	if v.is_empty():
		return false
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = g["n"]
	if g["tan_ok"]:
		arr[Mesh.ARRAY_TANGENT] = g["t"]
	arr[Mesh.ARRAY_TEX_UV] = g["uv"]
	arr[Mesh.ARRAY_TEX_UV2] = g["uv2"]
	var col := PackedColorArray()
	col.resize(v.size())
	col.fill(Color.WHITE)
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = g["i"]
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return true


# --------------------------------------------------------------------------------------
# Props
# --------------------------------------------------------------------------------------

## {mesh, paint: Color (imported default), anchors: Array [name, xf, extras], aabb} for a prop id.
## All opaque surfaces are merged into one (vertex colours, kit_prop.gdshader). `Paint` is either
## baked with `bake` or, when bake.r < 0, kept as its own surface taking the colour from the
## MultiMesh INSTANCE_CUSTOM.rgb (kit_paint.gdshader; such props have no SignPanel).
## `SignPanel` -> kit sign shader (CUSTOM = (seed, style, hue, 0)), `LightRed` blinks.
## variant: "" / "sodium" (orange lamp heads) / "blink" (amber flasher).
static func prop(id: String, variant := "", bake := Color(-1, 0, 0)) -> Dictionary:
	var key := "prop:%s:%s:%s" % [id, variant, bake.to_html()]
	if _cache.has(key):
		return _cache[key]
	var info := scene_info(PROP % id)
	var src: Mesh = info["meshes"].get(id)
	var d := {"id": id, "mesh": null, "paint": Color(0.5, 0.5, 0.5), "anchors": [], "aabb": AABB()}
	if src == null:
		push_error("kit: prop mesh %s not found" % id)
		_cache[key] = d
		return d
	for s in src.get_surface_count():
		var mt := src.surface_get_material(s)
		if mt and mt.resource_name == "Paint" and mt is StandardMaterial3D:
			d["paint"] = (mt as StandardMaterial3D).albedo_color
	d["mesh"] = _merge_vc(src, variant, bake, d["paint"])
	d["aabb"] = src.get_aabb()
	var an := []
	for nm in info["xf"]:
		if not info["meshes"].has(nm):
			an.append([str(nm), info["xf"][nm], info["extras"].get(nm, {})])
	d["anchors"] = an
	_cache[key] = d
	return d


static func _prop_mat() -> ShaderMaterial:
	if not _mats.has("prop"):
		var m := ShaderMaterial.new()
		m.shader = KIT_PROP
		_mats["prop"] = m
	return _mats["prop"]


static func _paint_mat(c: Color, rough: float, coat: float) -> ShaderMaterial:
	var key := "paint_%s_%d_%d" % [c.to_html(), int(rough * 100), int(coat * 10)]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = KIT_PAINT
		m.set_shader_parameter("default_color", c)
		m.set_shader_parameter("rough", rough)
		m.set_shader_parameter("coat", coat)
		_mats[key] = m
	return _mats[key]


## Merge every plain opaque surface into one vertex-coloured surface; keep the special ones.
static func _merge_vc(src: Mesh, variant: String, bake: Color, paint_default: Color, vehicle := false, lit := false) -> ArrayMesh:
	var merged := _acc()
	var cols := PackedColorArray()
	var kept := []          # [arrays, material]
	for s in src.get_surface_count():
		var mat := src.surface_get_material(s)
		var nm := mat.resource_name if mat else ""
		var arr := src.surface_get_arrays(s)
		var sm := mat as StandardMaterial3D
		var special := nm in ["SignPanel", "LightRed", "Emissive", "Glass", "LampGreen", "LampYellow", "LampRed",
			"PedRed", "PedGreen", "Headlight", "Taillight"]
		if sm == null or sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			special = true
		if nm == "Paint" and bake.r < 0.0:
			special = true
		if not special:
			var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var c: Color = sm.albedo_color
			if nm == "Paint":
				c = bake
			var uv2 := PackedVector2Array()
			uv2.resize(n)
			uv2.fill(Vector2(clampf(sm.roughness * (0.45 if nm == "Paint" else 0.7), 0.04, 1.0), sm.metallic))
			_append(merged, arr, uv2)
			var cc := PackedColorArray()
			cc.resize(n)
			cc.fill(c)
			cols.append_array(cc)
			continue
		var rep: Material = mat
		match nm:
			"Paint":
				rep = _paint_mat(paint_default, 0.22 if vehicle else 0.35, 0.8 if vehicle else 0.0)
			"SignPanel":
				rep = emit_mat()
			"LightRed":
				rep = _blink_red()
			"Emissive":
				if variant == "blink":
					rep = _blink_amber()
				elif variant == "sodium":
					var em := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					em.emission = Color(1.0, 0.55, 0.18)
					em.albedo_color = Color(1.0, 0.6, 0.3)
					em.emission_energy_multiplier = 6.0
					rep = em
				elif vehicle:
					var em := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					em.emission_energy_multiplier = 2.0 if lit else 0.0
					rep = em
			"Headlight":
				if vehicle:
					var em := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					em.emission_enabled = lit
					em.emission = Color(1.0, 0.95, 0.85)
					em.emission_energy_multiplier = 5.0
					rep = em
			"Taillight":
				if vehicle:
					var em := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					em.emission_enabled = true
					em.emission = Color(1.0, 0.05, 0.02)
					em.emission_energy_multiplier = 2.5 if lit else 0.15
					rep = em
		kept.append([arr, rep])
	var out := ArrayMesh.new()
	if not (merged["v"] as PackedVector3Array).is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = merged["v"]
		arr[Mesh.ARRAY_NORMAL] = merged["n"]
		if merged["tan_ok"]:
			arr[Mesh.ARRAY_TANGENT] = merged["t"]
		arr[Mesh.ARRAY_TEX_UV] = merged["uv"]
		arr[Mesh.ARRAY_TEX_UV2] = merged["uv2"]
		arr[Mesh.ARRAY_COLOR] = cols
		arr[Mesh.ARRAY_INDEX] = merged["i"]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(0, _prop_mat())
	for k in kept:
		var a: Array = k[0]
		var clean := []
		clean.resize(Mesh.ARRAY_MAX)
		for idx in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
			clean[idx] = a[idx]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, clean)
		out.surface_set_material(out.get_surface_count() - 1, k[1])
	return out


static func anchor(d: Dictionary, name: String) -> Transform3D:
	for a in d.get("anchors", []):
		if str(a[0]) == name:
			return a[1]
	return Transform3D()


## Raw (unmodified) mesh from a prop file, e.g. to build per-instance material overrides.
static func prop_source(id: String) -> Mesh:
	return scene_info(PROP % id)["meshes"].get(id)


# --------------------------------------------------------------------------------------
# Parked / waiting vehicles (static MultiMesh copies of the traffic GLBs)
# --------------------------------------------------------------------------------------

## {body, wheel_l, wheel_r (Meshes), wheels: Array[Vector3] (FL, FR, RL, RR centres), radius,
##  centre_z, len, w}. lit = headlights + tail lamps on (cars waiting at a light).
static func vehicle(kind: String, lit: bool) -> Dictionary:
	var key := "veh:%s:%s" % [kind, lit]
	if _cache.has(key):
		return _cache[key]
	var info := scene_info(VEH % [kind, kind])
	var d := {"body": null}
	var src: Mesh = info["meshes"].get("body")
	if src == null:
		_cache[key] = d
		return d
	var body := _merge_vc(src, "", Color(-1, 0, 0), Color(0.8, 0.8, 0.8), true, lit)
	d["body"] = body
	d["wheel_l"] = _merge_vc(info["meshes"].get("wheel_FL_mesh"), "", Color(0.1, 0.1, 0.1), Color(0.1, 0.1, 0.1))
	d["wheel_r"] = _merge_vc(info["meshes"].get("wheel_FR_mesh"), "", Color(0.1, 0.1, 0.1), Color(0.1, 0.1, 0.1))
	var ws: Array[Vector3] = []
	for w in ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		ws.append((info["xf"].get(w, Transform3D()) as Transform3D).origin)
	d["wheels"] = ws
	var ab: AABB = src.get_aabb()
	d["len"] = ab.size.z
	d["w"] = ab.size.x
	d["h"] = ab.size.y
	d["centre_z"] = ab.get_center().z
	d["head"] = (info["xf"].get("headlight_L", Transform3D()) as Transform3D).origin
	_cache[key] = d
	return d


# --------------------------------------------------------------------------------------
# Batching: one MultiMeshInstance3D per (mesh, lod mode, cell)
# --------------------------------------------------------------------------------------

class Batch:
	var groups := {}

	## lod_mode: 0 always, 1 = only nearer than lod_dist (LOD0), 2 = only beyond (LOD1).
	func add(name: String, mesh: Mesh, xf: Transform3D, col := Color.WHITE, custom := Color(0, 0, 0, 0),
			cell := 150.0, lod_mode := 0, lod_dist := 0.0, vis_end := 0.0, shadow := false) -> void:
		if mesh == null:
			return
		var c := Vector2i(floori(xf.origin.x / cell), floori(xf.origin.z / cell))
		var key := "%s|%d|%d|%d|%d" % [name, lod_mode, int(lod_dist), c.x, c.y]
		if not groups.has(key):
			groups[key] = {"name": name, "mesh": mesh, "xf": [], "col": [], "cu": [], "lod_mode": lod_mode,
				"lod_dist": lod_dist, "vis": vis_end, "shadow": shadow}
		var g: Dictionary = groups[key]
		g["xf"].append(xf)
		g["col"].append(col)
		g["cu"].append(custom)

	func count() -> int:
		var n := 0
		for k in groups:
			n += (groups[k]["xf"] as Array).size()
		return n

	func flush(parent: Node3D) -> int:
		var made := 0
		for key in groups:
			var g: Dictionary = groups[key]
			var xs: Array = g["xf"]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = g["mesh"]
			mm.instance_count = xs.size()
			for i in xs.size():
				mm.set_instance_transform(i, xs[i])
				mm.set_instance_color(i, g["col"][i])
				mm.set_instance_custom_data(i, g["cu"][i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "mm_" + str(g["name"])
			mmi.set_meta("cat", "mm_" + str(g["name"]))
			mmi.multimesh = mm
			if not g["shadow"]:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var lm: int = g["lod_mode"]
			if lm > 0:
				mmi.set_instance_shader_parameter("lod_mode", float(lm))
				mmi.set_instance_shader_parameter("lod_dist", float(g["lod_dist"]))
			var vis: float = g["vis"]
			if vis <= 0.0 and lm == 1:
				vis = float(g["lod_dist"]) + 260.0      # cell-level cull beyond the LOD0 range
			if vis > 0.0:
				mmi.visibility_range_end = vis
				mmi.visibility_range_end_margin = 40.0
			parent.add_child(mmi)
			made += 1
		groups.clear()
		return made
