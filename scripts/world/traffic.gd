extends Node3D
## Civilian night traffic (original GLB vehicles from assets/traffic/, no occupants).
##
## Race direction (interactive): each vehicle is an AnimatableBody3D (layer 1, kinematic) that
## follows the lap in lanes (drive on the left, the rightmost lane of wide roads is left free for
## racers), keeps its distance with an IDM car-following model, stops at red / yellow signals at
## the junction stop lines (track.junctions + track.signal_state()), changes lanes smoothly with
## indicators (overtaking slow vehicles, merging where the road narrows, moving over for a racer
## closing fast from behind), honks now and then, and gets knocked / spun when hit hard (animated
## knock-back with hazards blinking), then recovers into a lane and drives off.
## Opposite carriageways (track.opposite: avenue one-way pair, parallel expressway deck): visual
## oncoming traffic with lights on, no physics.
##
## API (used by ai_driver.gd and race.gd through track.traffic):
##   vehicles: Array[Dictionary] (race direction only):
##     body (AnimatableBody3D; frame: -Z = forward, +X = right, origin on the road at the
##           vehicle's bounding-box centre), kind, s (m along the lap, body centre), lat (m from
##           the centre line, + right), tlat (lateral target), v (m/s along the road), len, half_w,
##           stop_t (> 0 while stopped after a hit), knocked (bool), red (bool: held at a signal)
##   oncoming: Array[Dictionary] {node, kind, path, u, lane, v, len}  (visual only)
##   nearby(s, ahead) -> Array of {ds, lat, tlat, v, half_w, len}
##   stats: {red_stops, knocks, bumps, honks, lane_changes, yields}
## Settings: Game.settings["traffic"] (bool), ["traffic_density"] (0..2). Spawned by world_life.gd.

const Sfx := preload("res://scripts/audio/sfx.gd")
const BODY_SH := preload("res://shaders/traffic_body.gdshader")
const LAMP_SH := preload("res://shaders/traffic_lamps.gdshader")
const IND_SH := preload("res://shaders/traffic_indicator.gdshader")
const JP_FONT := preload("res://assets/fonts/NotoSansJP.ttf")
const LATIN_FONT := preload("res://assets/fonts/RussoOne-Regular.ttf")
const GLB_PATH := "res://assets/traffic/%s/%s.glb"

## Body box for collision / lane logic (docs/world-assets.md). cz = body bounding-box centre z in
## asset space (+Z = front); r = wheel radius; mass in kg for knock-back.
const KINDS := {
	"kei":     {"len": 3.47, "w": 1.48, "h": 1.89, "wheelbase": 2.35, "v": [12.0, 16.0], "weight": 4, "cz": 0.03, "r": 0.28, "mass": 850.0},
	"hatch":   {"len": 4.01, "w": 1.67, "h": 1.51, "wheelbase": 2.45, "v": [13.0, 18.0], "weight": 3, "cz": 0.07, "r": 0.29, "mass": 1050.0},
	"taxi":    {"len": 4.68, "w": 1.70, "h": 1.52, "wheelbase": 2.70, "v": [13.0, 18.0], "weight": 4, "cz": -0.10, "r": 0.305, "mass": 1400.0},
	"minivan": {"len": 4.79, "w": 1.70, "h": 1.87, "wheelbase": 2.85, "v": [12.0, 17.0], "weight": 3, "cz": -0.06, "r": 0.31, "mass": 1650.0},
	"truck":   {"len": 7.51, "w": 2.30, "h": 3.20, "wheelbase": 4.20, "v": [11.0, 15.0], "weight": 2, "cz": -0.56, "r": 0.40, "mass": 5500.0},
	"garbage": {"len": 5.67, "w": 1.86, "h": 2.50, "wheelbase": 2.80, "v": [9.0, 12.0],  "weight": 1, "cz": -0.35, "r": 0.36, "mass": 4200.0},
	"bus":     {"len": 10.89, "w": 2.49, "h": 3.04, "wheelbase": 5.60, "v": [10.0, 13.0], "weight": 1, "cz": -0.15, "r": 0.48, "mass": 11000.0},
}
## Per kind: [paint, livery] pairs (original fleet colours; early-2000s Japanese palette).
const PAINTS := {
	"kei": [["#f0f0ec", "#202326"], ["#cfd8dc", "#202326"], ["#e8dcc0", "#202326"], ["#7fa6c4", "#202326"], ["#3a4048", "#202326"]],
	"hatch": [["#a3202a", "#202326"], ["#e9e9e6", "#202326"], ["#b7bcc2", "#202326"], ["#1d2f55", "#202326"], ["#d9c9a0", "#202326"], ["#2c5e3f", "#202326"], ["#111214", "#202326"]],
	"taxi": [["#e7c13d", "#1f3a2d"], ["#151618", "#151618"], ["#f0efe8", "#7a1622"], ["#e98a2a", "#f0efe8"], ["#2e5f9a", "#f0efe8"], ["#5d8a3a", "#f0efe8"]],
	"minivan": [["#8f99a3", "#2a2d31"], ["#f1f1ee", "#2a2d31"], ["#3c4652", "#2a2d31"], ["#6e2230", "#2a2d31"], ["#c8b48a", "#2a2d31"]],
	"truck": [["#eef0f0", "#c3c8cc"], ["#2a4f8f", "#c3c8cc"], ["#eef0f0", "#e8e8e4"], ["#2f6b45", "#d6d9db"]],
	"garbage": [["#e9ebe6", "#2f7a4c"], ["#e9ebe6", "#2a5f9e"], ["#f2f2ee", "#9a6b1c"]],
	"bus": [["#ecece8", "#2a6fb0"], ["#ecece8", "#2f8a52"], ["#f0ede4", "#b8322a"], ["#e8e6dc", "#d07a18"]],
}
const DESTINATIONS := ["新海駅", "鏡浜埠頭", "夜光台", "灯町", "星見橋", "白波車庫", "新海港", "回送"]
const RACER_MASS := 1300.0

var _models := {}          ## kind -> {scene, body: ArrayMesh, wheels: {Mesh: ArrayMesh}, empties: {name: Transform3D}}
var _shared := {}          ## material / mesh cache

var track: Node3D
var race: Node3D                  ## to read race.cars (racers)
var density := 1.0
var vehicles: Array = []
var oncoming: Array = []
var stats := {"red_stops": 0, "knocks": 0, "bumps": 0, "honks": 0, "lane_changes": 0, "yields": 0}
var _rng := RandomNumberGenerator.new()
var _racers: Array = []           ## per physics frame: {node, pos, vel, s, lat, v, dy}
var _racer_hint := {}
var _honk_cool := 0.0
var _paths: Array = []            ## oncoming path data {pts, cum, total, width, lanes, elevated}


func _ready() -> void:
	_rng.seed = 911
	if track == null:
		return
	track.set("traffic", self)
	var t0 := Time.get_ticks_usec()
	_make_shared()
	_spawn_race_direction()
	_spawn_oncoming()
	print("[traffic] %d vehicles, %d oncoming, set up in %.0f ms" % [vehicles.size(), oncoming.size(), (Time.get_ticks_usec() - t0) / 1000.0])


# ======================================================================================
# assets
# ======================================================================================

func _make_shared() -> void:
	if _shared.has("body"):
		return
	var bm := ShaderMaterial.new()
	bm.shader = BODY_SH
	_shared["body"] = bm
	var lm := ShaderMaterial.new()
	lm.shader = LAMP_SH
	_shared["lamps"] = lm
	var im := ShaderMaterial.new()
	im.shader = IND_SH
	_shared["ind"] = im
	var bx := BoxMesh.new()
	bx.size = Vector3(0.13, 0.09, 0.04)
	_shared["ind_mesh"] = bx


## Loads the GLB once per kind and merges its surfaces: body -> [opaque, glass, lamps],
## each wheel mesh -> one surface (cached per traffic node).
func _model_data(kind: String) -> Dictionary:
	if _models.has(kind):
		return _models[kind]
	var scn: PackedScene = load(GLB_PATH % [kind, kind])
	var inst: Node3D = scn.instantiate()
	var data := {"scene": scn, "wheels": {}, "empties": {}}
	var body_mi := inst.get_node_or_null("body") as MeshInstance3D
	if body_mi:
		data["body"] = _merge_body(body_mi.mesh)
	for wn in ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		var wmi := inst.get_node_or_null("%s/%s_mesh" % [wn, wn]) as MeshInstance3D
		if wmi and not data["wheels"].has(wmi.mesh):
			data["wheels"][wmi.mesh] = _merge_wheel(wmi.mesh)
	for c in inst.get_children():
		if c is Node3D and not (c is MeshInstance3D):
			data["empties"][str(c.name)] = (c as Node3D).transform
	inst.free()
	_models[kind] = data
	return data


func _merge_body(mesh: Mesh) -> ArrayMesh:
	var opaque := _acc()
	var lamps := _acc()
	var out := ArrayMesh.new()
	var glass: Array = []
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si) as BaseMaterial3D
		var nm := mat.resource_name if mat else ""
		var arr := mesh.surface_get_arrays(si)
		if nm == "Glass":
			glass.append([arr, mat])
			continue
		var alb := mat.albedo_color.srgb_to_linear() if mat else Color(0.2, 0.2, 0.2)
		if nm in ["Headlight", "Taillight", "Emissive"]:
			var cls := 0.1 if nm == "Headlight" else (0.5 if nm == "Taillight" else 0.9)
			_append(lamps, arr, Color(alb.r, alb.g, alb.b, cls), Vector2.ZERO)
		else:
			var cls := 1.0 if nm == "Paint" else (0.66 if nm == "Livery" else 0.0)
			var rough := mat.roughness if mat else 0.6
			var metal := mat.metallic if mat else 0.0
			if nm == "Chrome":
				rough = minf(rough, 0.15)
				metal = maxf(metal, 0.9)
			_append(opaque, arr, Color(alb.r, alb.g, alb.b, cls), Vector2(rough, metal))
	_commit(out, opaque, _shared["body"])
	for g in glass:
		var ga: Array = g[0]
		var clean := []
		clean.resize(Mesh.ARRAY_MAX)
		clean[Mesh.ARRAY_VERTEX] = ga[Mesh.ARRAY_VERTEX]
		clean[Mesh.ARRAY_NORMAL] = ga[Mesh.ARRAY_NORMAL]
		clean[Mesh.ARRAY_INDEX] = ga[Mesh.ARRAY_INDEX]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, clean)
		out.surface_set_material(out.get_surface_count() - 1, g[1])
	_commit(out, lamps, _shared["lamps"])
	return out


func _merge_wheel(mesh: Mesh) -> ArrayMesh:
	var acc := _acc()
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si) as BaseMaterial3D
		var alb := mat.albedo_color.srgb_to_linear() if mat else Color(0.03, 0.03, 0.03)
		var rough := mat.roughness if mat else 0.8
		var metal := mat.metallic if mat else 0.0
		if mat and mat.resource_name == "Rim":
			rough = minf(rough, 0.3)
		_append(acc, mesh.surface_get_arrays(si), Color(alb.r, alb.g, alb.b, 0.0), Vector2(rough, metal))
	var out := ArrayMesh.new()
	_commit(out, acc, _shared["body"])
	return out


func _acc() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "uv2": PackedVector2Array(), "i": PackedInt32Array()}


func _append(acc: Dictionary, arr: Array, col: Color, uv2: Vector2) -> void:
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var vv: PackedVector3Array = acc["v"]
	var base := vv.size()
	vv.append_array(verts)
	acc["v"] = vv
	var nn: PackedVector3Array = acc["n"]
	var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
	if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == verts.size():
		nn.append_array(nrm)
	else:
		var fill := PackedVector3Array()
		fill.resize(verts.size())
		fill.fill(Vector3.UP)
		nn.append_array(fill)
	acc["n"] = nn
	var cc := PackedColorArray()
	cc.resize(verts.size())
	cc.fill(col)
	var ca: PackedColorArray = acc["c"]
	ca.append_array(cc)
	acc["c"] = ca
	var uu := PackedVector2Array()
	uu.resize(verts.size())
	uu.fill(uv2)
	var ua: PackedVector2Array = acc["uv2"]
	ua.append_array(uu)
	acc["uv2"] = ua
	var idx: Variant = arr[Mesh.ARRAY_INDEX]
	var ii := PackedInt32Array()
	if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
		ii = idx
	else:
		ii.resize(verts.size())
		for k in verts.size():
			ii[k] = k
	var dst: PackedInt32Array = acc["i"]
	var start := dst.size()
	dst.append_array(ii)
	if base > 0:
		for k in range(start, dst.size()):
			dst[k] += base
	acc["i"] = dst


func _commit(out: ArrayMesh, acc: Dictionary, mat: Material) -> void:
	if (acc["v"] as PackedVector3Array).is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = acc["v"]
	arrays[Mesh.ARRAY_NORMAL] = acc["n"]
	arrays[Mesh.ARRAY_COLOR] = acc["c"]
	arrays[Mesh.ARRAY_TEX_UV2] = acc["uv2"]
	arrays[Mesh.ARRAY_INDEX] = acc["i"]
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(out.get_surface_count() - 1, mat)


## Builds the visual model for one vehicle (asset frame: +Z front). Returns the node and the
## parts the simulation animates.
func _make_model(kind: String) -> Dictionary:
	var data := _model_data(kind)
	var scn: PackedScene = data["scene"]
	var model: Node3D = scn.instantiate()
	model.name = "Model"
	var out := {"node": model, "wheels": [], "steer": [], "ind_l": [], "ind_r": [], "body": null}
	var body_mi := model.get_node_or_null("body") as MeshInstance3D
	if body_mi and data.has("body"):
		body_mi.mesh = data["body"]
		body_mi.visibility_range_end = 460.0
		body_mi.visibility_range_end_margin = 20.0
		out["body"] = body_mi
		var pals: Array = PAINTS[kind]
		var pal: Array = pals[_rng.randi() % pals.size()]
		body_mi.set_instance_shader_parameter("paint", Color(pal[0]))
		body_mi.set_instance_shader_parameter("livery", Color(pal[1]))
		body_mi.set_instance_shader_parameter("head", 1.0)
		body_mi.set_instance_shader_parameter("brake", 0.0)
	for wn in ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		var piv := model.get_node_or_null(wn) as Node3D
		var wmi := model.get_node_or_null("%s/%s_mesh" % [wn, wn]) as MeshInstance3D
		if wmi:
			if data["wheels"].has(wmi.mesh):
				wmi.mesh = data["wheels"][wmi.mesh]
			wmi.visibility_range_end = 150.0
			wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			out["wheels"].append(wmi)
		if piv and wn.begins_with("wheel_F"):
			out["steer"].append(piv)
	var emp: Dictionary = data["empties"]
	# indicators / hazards (hidden until used); asset +X = the vehicle's left
	for hn in ["hazard_FL", "hazard_RL", "hazard_FR", "hazard_RR"]:
		if not emp.has(hn):
			continue
		var xf: Transform3D = emp[hn]
		var mi := MeshInstance3D.new()
		mi.mesh = _shared["ind_mesh"]
		mi.material_override = _shared["ind"]
		mi.position = xf.origin + xf.basis.z.normalized() * 0.03
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.visibility_range_end = 220.0
		model.add_child(mi)
		(out["ind_l"] if hn.ends_with("L") else out["ind_r"]).append(mi)
	match kind:
		"taxi":
			if emp.has("roof_lamp"):
				var lit := _rng.randf() < 0.75
				var word: String = ["TAXI", "TAXI", "個人"][_rng.randi() % 3]
				for face: float in [1.0, -1.0]:
					var l := Label3D.new()
					l.text = word
					l.font = JP_FONT if word.unicode_at(0) > 255 else LATIN_FONT
					l.font_size = 40
					l.pixel_size = 0.0035
					l.modulate = Color(0.05, 0.05, 0.06) if lit else Color(0.25, 0.25, 0.25)
					l.shaded = false
					l.double_sided = false
					l.position = (emp["roof_lamp"] as Transform3D).origin + Vector3(0, 0.0, 0.08 * face)
					l.rotation.y = 0.0 if face > 0.0 else PI
					l.visibility_range_end = 90.0
					l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					model.add_child(l)
				if body_mi:
					body_mi.set_instance_shader_parameter("emis", Color(1.0, 0.86, 0.55, 2.2 if lit else 0.15))
		"bus":
			if emp.has("dest_board"):
				var l := Label3D.new()
				l.text = DESTINATIONS[_rng.randi() % DESTINATIONS.size()]
				l.font = JP_FONT
				l.font_size = 34
				l.pixel_size = 0.0048
				l.modulate = Color(2.6, 1.15, 0.2)
				l.shaded = false
				l.double_sided = false
				l.position = (emp["dest_board"] as Transform3D).origin + Vector3(0, 0, 0.015)
				l.visibility_range_end = 160.0
				l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				model.add_child(l)
			if body_mi:
				body_mi.set_instance_shader_parameter("emis", Color(1.0, 0.5, 0.1, 0.12))
		"garbage":
			if body_mi:
				body_mi.set_instance_shader_parameter("emis", Color(1.0, 0.5, 0.05, 6.0))
				body_mi.set_instance_shader_parameter("emis_blink", 1.0)
	out["empties"] = emp
	return out


## Body-frame (-Z forward) position of an asset-space point (model rotated 180 deg and
## shifted by the kind's centre offset).
func _to_body(kind: String, p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, -p.z + float(KINDS[kind]["cz"]))


# ======================================================================================
# spawning
# ======================================================================================

func _spawn_race_direction() -> void:
	var L: float = track.length
	var n := int(L / 185.0 * clampf(density, 0.0, 2.0))
	var start_s := float(track.layout.get("start_offset", 40.0))
	var kinds := _weighted()
	var placed := 0
	var tries := 0
	while placed < n and tries < n * 8:
		tries += 1
		var s := fposmod((placed + 0.5) / float(n) * L + _rng.randf_range(-40.0, 40.0), L)
		var rel := fposmod(s - start_s, L)
		if rel < 260.0 or rel > L - 140.0:
			s = fposmod(start_s + 260.0 + _rng.randf_range(0.0, 200.0) + placed * 37.0, L)
			rel = fposmod(s - start_s, L)
			if rel < 260.0 or rel > L - 140.0:
				continue
		var kind: String = kinds[_rng.randi() % kinds.size()]
		var i := _idx_at(s)
		var lane := _rng.randi_range(0, _lanes_used(i) - 1)
		var lat := _lane_lat(i, lane, kind)
		if _too_close(s, lat, 20.0):
			continue
		_spawn(kind, s, lane, lat)
		placed += 1


func _weighted() -> Array:
	var kinds := []
	for k in KINDS:
		for _w in int(KINDS[k]["weight"]):
			kinds.append(k)
	return kinds


func _spawn(kind: String, s: float, lane: int, lat: float) -> void:
	var spec: Dictionary = KINDS[kind]
	var body := AnimatableBody3D.new()
	body.name = "Traffic_%s_%d" % [kind, vehicles.size()]
	body.sync_to_physics = true
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(spec["w"], float(spec["h"]) - 0.3, spec["len"])
	cs.shape = bs
	cs.position = Vector3(0, float(spec["h"]) * 0.5 + 0.15, 0)
	body.add_child(cs)
	add_child(body)
	body.global_transform = _xf_at(s, lat)
	var mdl := _make_model(kind)
	var model: Node3D = mdl["node"]
	model.rotation.y = PI          # asset front +Z -> traffic frame front -Z
	model.position.z = float(spec["cz"])
	body.add_child(model)
	# headlight beam on the road
	var emp: Dictionary = mdl["empties"]
	var hp := Vector3(0, 0.75, -float(spec["len"]) * 0.5)
	if emp.has("headlight_L"):
		var hl: Vector3 = (emp["headlight_L"] as Transform3D).origin
		hp = _to_body(kind, Vector3(0.0, hl.y, hl.z))
	var sl := SpotLight3D.new()
	sl.light_color = Color(1.0, 0.94, 0.82)
	sl.light_energy = 4.0
	sl.spot_range = 28.0
	sl.spot_angle = 34.0
	sl.spot_attenuation = 1.2
	sl.shadow_enabled = false
	sl.distance_fade_enabled = true
	sl.distance_fade_begin = 110.0
	sl.distance_fade_length = 30.0
	sl.position = hp + Vector3(0, 0.1, -0.25)
	sl.rotation.x = -0.12
	body.add_child(sl)
	var vr: Array = spec["v"]
	var cruise := _rng.randf_range(vr[0], vr[1])
	vehicles.append({"body": body, "kind": kind, "s": s, "lat": lat, "tlat": lat, "lat_v": 0.0, "lane": lane,
		"v": cruise * 0.6, "cruise": cruise, "len": spec["len"], "half_w": float(spec["w"]) * 0.5,
		"mass": spec["mass"], "r": spec["r"], "stop_t": 0.0, "cool": 0.0, "knocked": false, "k_lat_v": 0.0,
		"yaw": 0.0, "yaw_v": 0.0, "red": false, "was_red": false, "brake": false, "ind": 0, "hazard": false,
		"pend_lane": -1, "pend_t": 0.0, "lc_cool": _rng.randf_range(2.0, 6.0), "yield_off": 0.0,
		"honk_cool": 0.0, "model": mdl, "steer": 0.0})


func _spawn_oncoming() -> void:
	var opp: Variant = track.get("opposite")
	if not (opp is Array):
		return
	var budget := int(16 * clampf(density, 0.0, 2.0))
	var kinds := _weighted()
	for path in opp:
		var pts: PackedVector3Array = path["pts"]
		if pts.size() < 10:
			continue
		var cum := PackedFloat32Array()
		cum.resize(pts.size())
		for k in range(1, pts.size()):
			cum[k] = cum[k - 1] + pts[k].distance_to(pts[k - 1])
		var total: float = cum[-1]
		var elevated := bool(path.get("elevated", false))
		# safety: never show an oncoming car where its path comes over / onto the race road
		var hide := PackedByteArray()
		hide.resize(pts.size())
		var w_half := float(path.get("width", 10.0)) * 0.5
		for k in pts.size():
			var i: int = track.nearest_sample(pts[k])
			var d: Vector3 = pts[k] - track.pts[i]
			var clear := absf(d.dot(track.rights[i])) - float(track.half_w[i]) - w_half
			hide[k] = 1 if clear < 1.0 and absf(d.y) < 6.5 else 0
		_paths.append({"pts": pts, "cum": cum, "total": total, "width": float(path.get("width", 10.0)),
			"lanes": int(path.get("lanes", 2)), "elevated": elevated, "hide": hide})
		var pi := _paths.size() - 1
		var n := mini(int(total / (85.0 if elevated else 70.0) * clampf(density, 0.0, 2.0)), budget)
		budget -= n
		for k in n:
			var kind: String = kinds[_rng.randi() % kinds.size()]
			if elevated and kind == "garbage":
				kind = "hatch"
			var spec: Dictionary = KINDS[kind]
			var mdl := _make_model(kind)
			var holder := Node3D.new()
			holder.name = "Oncoming_%s_%d" % [kind, oncoming.size()]
			add_child(holder)
			var model: Node3D = mdl["node"]
			model.rotation.y = PI
			model.position.z = float(spec["cz"])
			holder.add_child(model)
			var vr: Array = spec["v"]
			var cruise := _rng.randf_range(vr[0], vr[1]) * (1.45 if elevated else 1.0)
			oncoming.append({"node": holder, "kind": kind, "path": pi, "u": (k + _rng.randf_range(0.1, 0.8)) / float(n) * total,
				"lane": _rng.randi_range(0, int(_paths[pi]["lanes"]) - 1), "v": cruise, "cruise": cruise,
				"len": spec["len"], "r": spec["r"], "model": mdl, "brake": false})


# ======================================================================================
# simulation
# ======================================================================================

func _physics_process(delta: float) -> void:
	if track == null:
		return
	_honk_cool = maxf(_honk_cool - delta, 0.0)
	_update_racers()
	for v in vehicles:
		_drive(v, delta)
	for v in vehicles:
		_check_hits(v)
		_apply(v, delta)
	for o in oncoming:
		_drive_oncoming(o, delta)


func _update_racers() -> void:
	_racers.clear()
	if race == null or not is_instance_valid(race):
		return
	var cs: Variant = race.get("cars")
	if not (cs is Array):
		return
	for c in cs:
		if not is_instance_valid(c) or not (c is RigidBody3D):
			continue
		var rb := c as RigidBody3D
		var p := rb.global_position
		var id := rb.get_instance_id()
		var i: int = track.nearest_sample(p, int(_racer_hint.get(id, -1)), 40)
		_racer_hint[id] = i
		var d: Vector3 = p - track.pts[i]
		var t: Vector3 = track.tans[i]
		_racers.append({"node": rb, "pos": p, "vel": rb.linear_velocity, "s": fposmod(float(track.dists[i]) + d.dot(t), track.length),
			"lat": d.dot(track.rights[i]), "v": rb.linear_velocity.dot(t), "dy": absf(d.y)})


func _drive(v: Dictionary, dt: float) -> void:
	var L: float = track.length
	var kind: String = v["kind"]
	v["cool"] = maxf(float(v["cool"]) - dt, 0.0)
	v["honk_cool"] = maxf(float(v["honk_cool"]) - dt, 0.0)
	v["lc_cool"] = float(v["lc_cool"]) - dt
	var i := _idx_at(v["s"])
	if v["knocked"]:
		_knocked(v, dt)
		return
	if float(v["stop_t"]) > 0.0:
		v["stop_t"] = float(v["stop_t"]) - dt
		v["v"] = move_toward(float(v["v"]), 0.0, 7.0 * dt)
		v["brake"] = true
		v["hazard"] = true
		v["ind"] = 0
		if float(v["stop_t"]) <= 0.0:
			v["cool"] = 6.0
			v["lane"] = _nearest_lane(i, float(v["lat"]), kind)
			v["pend_lane"] = -1
		v["s"] = fposmod(float(v["s"]) + float(v["v"]) * dt, L)
		return
	if v["hazard"] and float(v["cool"]) < 3.0:
		v["hazard"] = false
	# --- lanes available here and 50 m ahead (merge early where the road narrows)
	var used := mini(_lanes_used(i), _lanes_used(_idx_at(float(v["s"]) + 50.0)))
	if int(v["lane"]) > used - 1 and int(v["pend_lane"]) < 0:
		_request_lane(v, used - 1)
	# --- desired speed: cruise x zone, slower in bends, creeping while straightening after a spin
	var v0: float = v["cruise"]
	match str(track.zones[i]):
		"highway":
			v0 *= 1.4
		"street":
			v0 *= 0.85
		"tunnel":
			v0 *= 1.1
	var ka := absf(float(track.curv[_idx_at(float(v["s"]) + 20.0)]))
	if ka > 0.001:
		v0 = minf(v0, sqrt(2.6 / ka))
	if absf(float(v["yaw"])) > 0.12:
		v0 = minf(v0, 3.0)
	# --- leader: vehicles, racers, signals
	var gap := 999.0
	var lead_v := v0
	var my_s: float = v["s"]
	var my_len: float = v["len"]
	var lat: float = v["lat"]
	var tlat: float = v["tlat"]
	for o in vehicles:
		if o == v:
			continue
		var ds := fposmod(float(o["s"]) - my_s, L)
		if ds <= 0.01 or ds > 90.0:
			continue
		var reach: float = float(o["half_w"]) + float(v["half_w"]) + 0.35
		if absf(float(o["lat"]) - lat) < reach or absf(float(o["lat"]) - tlat) < reach or absf(float(o["tlat"]) - lat) < reach * 0.8:
			var g: float = ds - (float(o["len"]) + my_len) * 0.5
			if g < gap:
				gap = g
				lead_v = float(o["v"])
	var racer_behind := {}
	for r in _racers:
		if float(r["dy"]) > 3.0:
			continue
		var ds := fposmod(float(r["s"]) - my_s, L)
		if ds > L * 0.5:
			ds -= L
		var dl := absf(float(r["lat"]) - lat)
		if ds > 0.0 and ds < 70.0 and dl < float(v["half_w"]) + 1.2:
			var g: float = ds - my_len * 0.5 - 2.3
			if g < gap:
				gap = g
				lead_v = maxf(float(r["v"]), 0.0)
		elif ds < 0.0 and ds > -75.0 and dl < float(v["half_w"]) + 2.2 and float(r["v"]) - float(v["v"]) > 9.0:
			if racer_behind.is_empty() or ds > float(racer_behind["ds"]):
				racer_behind = {"ds": ds, "close": float(r["v"]) - float(v["v"])}
	v["red"] = false
	var jl: Variant = track.get("junctions")
	if jl is Array:
		for j in (jl as Array).size():
			var jn: Dictionary = jl[j]
			var d := fposmod(float(jn["s_stop"]) - (my_s + my_len * 0.5), L)
			if d > 150.0:
				continue
			var st: int = track.signal_state(j)
			var cur_v: float = v["v"]
			# yellow: stop only if it can comfortably
			var hold := st == 2 or (st == 1 and d > cur_v * cur_v / (2.0 * 3.2) + 2.5)
			if hold and d - 0.8 < gap:
				gap = maxf(d - 0.8, 0.0)
				lead_v = 0.0
				v["red"] = true
	# --- IDM car following
	var cv: float = v["v"]
	var a_max := 1.5 if kind in ["kei", "hatch", "taxi", "minivan"] else 1.0
	var b_cmf := 2.4
	var dv := cv - lead_v
	var s_star := 2.0 + maxf(0.0, cv * 1.25 + cv * dv / (2.0 * sqrt(a_max * b_cmf)))
	var acc := a_max * (1.0 - pow(cv / maxf(v0, 0.5), 4.0) - pow(s_star / maxf(gap, 0.1), 2.0))
	acc = clampf(acc, -9.0, a_max)
	cv = clampf(cv + acc * dt, 0.0, 40.0)
	v["v"] = cv
	v["brake"] = acc < -0.7 or (cv < 0.3 and gap < 30.0)
	if v["red"] and cv < 0.4 and not v["was_red"]:
		v["was_red"] = true
		stats["red_stops"] += 1
	elif not v["red"]:
		v["was_red"] = false
	# --- lane changes
	if int(v["pend_lane"]) >= 0:
		v["pend_t"] = float(v["pend_t"]) - dt
		if float(v["pend_t"]) <= 0.0:
			var forced := int(v["lane"]) >= used
			if forced or _lane_free(v, int(v["pend_lane"]), 14.0, 9.0):
				v["lane"] = v["pend_lane"]
				stats["lane_changes"] += 1
			v["pend_lane"] = -1
	elif not racer_behind.is_empty() and int(v["lane"]) > 0 and float(racer_behind["ds"]) < -15.0 and float(v["lc_cool"]) < 1.5 \
			and _lane_free(v, int(v["lane"]) - 1, 16.0, 6.0):
		_request_lane(v, int(v["lane"]) - 1, 0.5)   # move over (left) for the racer closing from behind
		v["lc_cool"] = 4.0
		stats["yields"] += 1
	elif float(v["lc_cool"]) <= 0.0 and not v["red"]:
		v["lc_cool"] = _rng.randf_range(2.0, 5.0)
		var lane: int = v["lane"]
		if gap < 40.0 and lead_v < v0 - 3.0:
			var cand: Array = [lane + 1, lane - 1] if _rng.randf() < 0.6 else [lane - 1, lane + 1]
			for c in cand:
				if c >= 0 and c < used and _lane_free(v, c, 24.0, 12.0):
					_request_lane(v, c)
					break
		elif _rng.randf() < 0.06 and used > 1:
			var c2 := clampi(lane + (1 if _rng.randf() < 0.5 else -1), 0, used - 1)
			if c2 != lane and _lane_free(v, c2, 30.0, 15.0):
				_request_lane(v, c2)
	# racer closing fast in my lane: tuck to the left edge of the lane; sometimes honk
	if not racer_behind.is_empty():
		v["yield_off"] = move_toward(float(v["yield_off"]), -0.55, 0.6 * dt)
		if float(racer_behind["ds"]) > -22.0 and float(racer_behind["close"]) > 14.0:
			_maybe_honk(v, 0.25)
	else:
		v["yield_off"] = move_toward(float(v["yield_off"]), 0.0, 0.4 * dt)
	# --- lateral motion
	var want := _lane_lat(i, int(v["lane"]), kind) + float(v["yield_off"])
	var lo := -(float(track.usable_l[i]) - float(v["half_w"]) - 0.35)
	var hi := float(track.usable_r[i]) - float(v["half_w"]) - 0.35
	want = clampf(want, lo, hi)
	v["tlat"] = want
	var des := clampf((want - lat) * 0.9, -1.5, 1.5)
	v["lat_v"] = move_toward(float(v["lat_v"]), des, 2.2 * dt)
	v["lat"] = lat + float(v["lat_v"]) * dt
	# indicator: pending change or still crossing over
	var ind := 0
	if int(v["pend_lane"]) >= 0:
		ind = -1 if int(v["pend_lane"]) < int(v["lane"]) else 1
	elif absf(want - float(v["lat"])) > 0.45 and absf(float(v["yield_off"])) < 0.3:
		ind = -1 if want < float(v["lat"]) else 1
	v["ind"] = ind
	# straighten after a spin
	v["yaw"] = move_toward(float(v["yaw"]), 0.0, 0.45 * dt * clampf(cv / 2.0, 0.25, 1.0))
	v["s"] = fposmod(my_s + cv * dt, L)


func _request_lane(v: Dictionary, lane: int, delay := 1.1) -> void:
	if lane == int(v["lane"]) or lane < 0:
		return
	v["pend_lane"] = lane
	v["pend_t"] = delay


## Is lane `lane` free from `back` m behind to `front` m ahead of v (other vehicles and racers)?
func _lane_free(v: Dictionary, lane: int, front: float, back: float) -> bool:
	var L: float = track.length
	var i := _idx_at(v["s"])
	var lat := _lane_lat(i, lane, v["kind"])
	for o in vehicles:
		if o == v:
			continue
		var ds := fposmod(float(o["s"]) - float(v["s"]), L)
		if ds > L * 0.5:
			ds -= L
		var half := (float(o["len"]) + float(v["len"])) * 0.5
		if ds < front + half and ds > -(back + half):
			if absf(float(o["lat"]) - lat) < float(o["half_w"]) + float(v["half_w"]) + 0.4 or absf(float(o["tlat"]) - lat) < 1.5:
				return false
	for r in _racers:
		var ds := fposmod(float(r["s"]) - float(v["s"]), L)
		if ds > L * 0.5:
			ds -= L
		if ds < front and ds > -(back + 25.0) and absf(float(r["lat"]) - lat) < 2.6:
			return false
	return true


func _maybe_honk(v: Dictionary, chance: float) -> void:
	if _honk_cool > 0.0 or float(v["honk_cool"]) > 0.0:
		return
	v["honk_cool"] = 12.0
	if _rng.randf() > chance:
		return
	_honk_cool = 3.5
	stats["honks"] += 1
	var pitches := {"bus": 0.72, "truck": 0.8, "garbage": 0.85, "kei": 1.28, "hatch": 1.12}
	var pitch := float(pitches.get(v["kind"], 1.0))
	var body: Node3D = v["body"]
	Sfx.oneshot_3d(self, "horn", body.global_position + Vector3.UP, -5.0, pitch * _rng.randf_range(0.97, 1.03))


## Racer contact: proximity + closing speed. Hard hits knock the vehicle (animated push and
## spin, share of the racer's momentum by mass), light ones stop it with hazards.
func _check_hits(v: Dictionary) -> void:
	if float(v["cool"]) > 0.0 or v["knocked"]:
		return
	var body: AnimatableBody3D = v["body"]
	var inv := body.global_transform.affine_inverse()
	var fwd := -body.global_basis.z
	var my_vel: Vector3 = fwd * float(v["v"])
	for r in _racers:
		var lp: Vector3 = inv * (r["pos"] as Vector3)
		if absf(lp.x) > float(v["half_w"]) + 1.05 or absf(lp.z) > float(v["len"]) * 0.5 + 2.3 or absf(lp.y) > 2.5:
			continue
		var rel: Vector3 = (r["vel"] as Vector3) - my_vel
		var toward: Vector3 = body.global_position - (r["pos"] as Vector3)
		toward.y = 0.0
		if rel.length() < 4.0 or rel.dot(toward.normalized()) < 1.5:
			continue
		var i := _idx_at(v["s"])
		var t: Vector3 = track.tans[i]
		var rt: Vector3 = track.rights[i]
		var k := RACER_MASS / (RACER_MASS + float(v["mass"])) * 1.25
		var sev := rel.length()
		if sev > 7.0:
			var side := rel.dot(rt) * k
			v["v"] = clampf(float(v["v"]) + rel.dot(t) * k, -6.0, 45.0)
			v["k_lat_v"] = side
			var arm := clampf(lp.z / (float(v["len"]) * 0.5), -1.0, 1.0)
			v["yaw_v"] = clampf(float(v["yaw_v"]) + side * arm * 0.55 + _rng.randf_range(-0.3, 0.3) * k * sev * 0.1, -4.0, 4.0)
			v["knocked"] = true
			v["hazard"] = true
			v["brake"] = true
			v["stop_t"] = 0.0
			stats["knocks"] += 1
		else:
			v["stop_t"] = _rng.randf_range(2.5, 4.5)
			v["v"] = maxf(float(v["v"]) + rel.dot(t) * k * 0.5, 0.0)
			v["hazard"] = true
			stats["bumps"] += 1
		v["cool"] = 1.6
		v["pend_lane"] = -1
		_maybe_honk(v, 0.6)
		break


func _knocked(v: Dictionary, dt: float) -> void:
	var L: float = track.length
	var i := _idx_at(v["s"])
	v["v"] = move_toward(float(v["v"]), 0.0, 6.5 * dt)
	v["k_lat_v"] = move_toward(float(v["k_lat_v"]), 0.0, 6.5 * dt)
	v["yaw_v"] = move_toward(float(v["yaw_v"]), 0.0, 3.2 * dt)
	var lat: float = float(v["lat"]) + float(v["k_lat_v"]) * dt
	var lo := -(float(track.usable_l[i]) - float(v["half_w"]) - 0.1)
	var hi := float(track.usable_r[i]) - float(v["half_w"]) - 0.1
	if lat < lo or lat > hi:
		lat = clampf(lat, lo, hi)
		v["k_lat_v"] = -float(v["k_lat_v"]) * 0.25        # bounced off the kerb / barrier
		v["yaw_v"] = float(v["yaw_v"]) * 0.6
	v["lat"] = lat
	v["tlat"] = lat
	v["lat_v"] = 0.0
	v["ind"] = 0
	v["yaw"] = wrapf(float(v["yaw"]) + float(v["yaw_v"]) * dt, -PI, PI)
	v["s"] = fposmod(float(v["s"]) + float(v["v"]) * dt, L)
	v["brake"] = true
	v["hazard"] = true
	if absf(float(v["v"])) < 0.3 and absf(float(v["k_lat_v"])) < 0.2 and absf(float(v["yaw_v"])) < 0.1:
		v["knocked"] = false
		v["v"] = 0.0
		v["stop_t"] = _rng.randf_range(3.0, 5.0)
		v["cool"] = 1.0


func _apply(v: Dictionary, dt: float) -> void:
	var body: AnimatableBody3D = v["body"]
	var cv: float = v["v"]
	var head_yaw := -atan2(float(v["lat_v"]), maxf(absf(cv), 2.0))
	var xf := _xf_at(v["s"], v["lat"])
	xf.basis = xf.basis * Basis(Vector3.UP, float(v["yaw"]) + head_yaw)
	body.global_transform = xf
	var mdl: Dictionary = v["model"]
	var spin := cv / float(v["r"]) * dt
	for w in mdl["wheels"]:
		var wn := w as Node3D
		wn.rotation.x = wrapf(wn.rotation.x + spin, -PI, PI)
	var steer := clampf(head_yaw * 2.6 - float(v["yaw_v"]) * 0.15, -0.4, 0.4)
	v["steer"] = lerpf(float(v["steer"]), steer, clampf(dt * 6.0, 0.0, 1.0))
	for p in mdl["steer"]:
		(p as Node3D).rotation.y = float(v["steer"])
	var bmi: MeshInstance3D = mdl["body"]
	var brake_now: bool = v["brake"]
	if bmi and brake_now != bool(v.get("_brake_shown", false)):
		v["_brake_shown"] = brake_now
		bmi.set_instance_shader_parameter("brake", 1.0 if brake_now else 0.0)
	var ind: int = v["ind"]
	var hz: bool = v["hazard"]
	var key := 9 if hz else ind
	if key != int(v.get("_ind_shown", 0)):
		v["_ind_shown"] = key
		for mi in mdl["ind_l"]:
			(mi as Node3D).visible = hz or ind < 0
		for mi in mdl["ind_r"]:
			(mi as Node3D).visible = hz or ind > 0


func _drive_oncoming(o: Dictionary, dt: float) -> void:
	var pd: Dictionary = _paths[o["path"]]
	var total: float = pd["total"]
	var gap := 999.0
	var lead_v: float = o["cruise"]
	for q in oncoming:
		if q == o or q["path"] != o["path"] or q["lane"] != o["lane"]:
			continue
		var ds := fposmod(float(q["u"]) - float(o["u"]), total)
		if ds > 0.01 and ds < 80.0:
			var g := ds - (float(q["len"]) + float(o["len"])) * 0.5
			if g < gap:
				gap = g
				lead_v = q["v"]
	var cv: float = o["v"]
	var v0: float = o["cruise"]
	var dv := cv - lead_v
	var s_star := 2.0 + maxf(0.0, cv * 1.2 + cv * dv / (2.0 * sqrt(1.3 * 2.4)))
	var acc := clampf(1.3 * (1.0 - pow(cv / v0, 4.0) - pow(s_star / maxf(gap, 0.1), 2.0)), -8.0, 1.3)
	cv = clampf(cv + acc * dt, 0.0, 40.0)
	o["v"] = cv
	o["u"] = fposmod(float(o["u"]) + cv * dt, total)
	var brake_now := acc < -0.7
	var cum: PackedFloat32Array = pd["cum"]
	var pts: PackedVector3Array = pd["pts"]
	var u: float = o["u"]
	var k := clampi(cum.bsearch(u) - 1, 0, pts.size() - 2)
	var seg := maxf(cum[k + 1] - cum[k], 0.001)
	var p := pts[k].lerp(pts[k + 1], clampf((u - cum[k]) / seg, 0.0, 1.0))
	var t := pts[mini(k + 2, pts.size() - 1)] - pts[maxi(k - 1, 0)]
	var th := Vector3(t.x, 0.0, t.z).normalized()
	var r := th.cross(Vector3.UP)
	var w: float = float(pd["width"]) - 1.0
	var lanes: int = pd["lanes"]
	var lat := -w * 0.5 + (float(o["lane"]) + 0.5) * w / lanes
	var fwd := t.normalized()
	var up := r.cross(fwd).normalized()
	if up.y < 0.0:
		up = -up
	var node: Node3D = o["node"]
	node.global_transform = Transform3D(Basis.looking_at(fwd, up), p + r * lat)
	var hidden: bool = (pd["hide"] as PackedByteArray)[k] == 1
	if node.visible == hidden:
		node.visible = not hidden
	var mdl: Dictionary = o["model"]
	var spin := cv / float(o["r"]) * dt
	for wm in mdl["wheels"]:
		var wn := wm as Node3D
		wn.rotation.x = wrapf(wn.rotation.x + spin, -PI, PI)
	if brake_now != bool(o["brake"]):
		o["brake"] = brake_now
		var bmi: MeshInstance3D = mdl["body"]
		if bmi:
			bmi.set_instance_shader_parameter("brake", 1.0 if brake_now else 0.0)


## Vehicles ahead of distance s (wrap-aware) within `ahead` metres, plus those still
## alongside (ds down to -(len/2 + 4)) so a passing car keeps its line. A spun vehicle reports
## its effective half width.
func nearby(s: float, ahead: float) -> Array:
	var out := []
	var L: float = track.length
	for v in vehicles:
		var ds := fposmod(float(v["s"]) - s, L)
		if ds > L * 0.5:
			ds -= L
		if ds > -(float(v["len"]) * 0.5 + 4.0) and ds <= ahead:
			var y: float = v["yaw"]
			var hw: float = float(v["half_w"]) * absf(cos(y)) + float(v["len"]) * 0.5 * absf(sin(y))
			out.append({"ds": ds, "lat": v["lat"], "tlat": v["tlat"], "v": v["v"], "half_w": hw, "len": v["len"]})
	return out


# --------------------------------------------------------------------------------------
# lanes / frames
# --------------------------------------------------------------------------------------

func _idx_at(s: float) -> int:
	var m: int = track.pts.size()
	return posmod(int(fposmod(s, track.length) / float(track.STEP)), m)


func _xf_at(s: float, lat: float) -> Transform3D:
	var m: int = track.pts.size()
	var f: float = fposmod(s, track.length) / float(track.STEP)
	var i0 := int(f) % m
	var i1 := (i0 + 1) % m
	var t: float = f - floorf(f)
	var p: Vector3 = (track.pts[i0] as Vector3).lerp(track.pts[i1], t)
	var r: Vector3 = (track.rights[i0] as Vector3).lerp(track.rights[i1], t).normalized()
	var fwd: Vector3 = (track.tans[i0] as Vector3).lerp(track.tans[i1], t).normalized()
	var up := r.cross(fwd).normalized()
	if up.y < 0.0:
		up = -up
	return Transform3D(Basis.looking_at(fwd, up), p + r * lat)


## Painted lanes across the carriageway (all race direction).
func _lanes_total(i: int) -> int:
	match str(track.zones[i]):
		"avenue":
			return 6
		"highway", "harbor":
			return 4
	return 2


## Lanes traffic may use (from the left, drive on the left); the right-hand lane stays free.
func _lanes_used(i: int) -> int:
	return maxi(_lanes_total(i) - 1, 1)


func _lane_lat(i: int, lane: int, kind: String) -> float:
	var hw: float = track.half_w[i]
	var n := _lanes_total(i)
	var lw := (hw * 2.0 - 1.2) / n
	var lat := -hw + 0.6 + (clampi(lane, 0, n - 1) + 0.5) * lw
	var half: float = float(KINDS[kind]["w"]) * 0.5
	return clampf(lat, -(float(track.usable_l[i]) - half - 0.5), float(track.usable_r[i]) - half - 0.5)


func _nearest_lane(i: int, lat: float, kind: String) -> int:
	var best := 0
	var bd := INF
	for k in _lanes_used(i):
		var d := absf(_lane_lat(i, k, kind) - lat)
		if d < bd:
			bd = d
			best = k
	return best


func _too_close(s: float, lat: float, d: float) -> bool:
	for v in vehicles:
		if absf(float(v["s"]) - s) < d and absf(float(v["lat"]) - lat) < 2.5:
			return true
	return false
