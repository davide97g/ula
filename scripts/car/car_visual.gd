extends Node3D
## Looks of a car (used by the race car and the garage showroom): loads
## assets/cars/<id>/<id>.glb (docs/car-contract.md), shows one variant per body-kit slot
## (incl. widebody), paints with car_paint.gdshader (vinyls + stickers), glass with
## car_glass.gdshader (tint, sun strip, rear-window graphic), swaps rims, wheel stance
## (camber + offset + widebody track), underglow neon (steady / pulse / chase), head/tail
## light colours, pop-up headlights (cars that have popup_L/R), coloured tyre smoke,
## exhaust flames. A placeholder body is built when the model is missing.
## Wheels follow a Car node (set `car`) or stay put in the garage.

const PAINT := preload("res://shaders/car_paint.gdshader")
const GLASS := preload("res://shaders/car_glass.gdshader")
const CarStats := preload("res://scripts/car/car_stats.gd")

const SLOTS := {"bumper_f": "bumper_f_", "bumper_r": "bumper_r_", "skirt": "skirt_",
	"spoiler": "spoiler_", "hood": "hood_", "roof_scoop": "roof_scoop_", "exhaust_tip": "exhaust_",
	"widebody": "widebody_"}
const POPUP_ANGLE := 60.0        ## degrees, same as tools/blender/build_cars.py POPUP_ANGLE
const WHEELS := ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]

var car: RigidBody3D            ## optional physics car to follow
var config := {}
## Car space (-Z forward), for physics. Includes the stance track change (widebody variant +
## wheel offset): CarStats.WIDEBODY_TRACK[vis.widebody] + CarStats.OFFSET[offset] per side.
var wheel_positions: Array[Vector3] = []
var _model_wheel_pos: Array[Vector3] = []  ## model space (+Z forward), for visuals (with stance)
var _base_wheel_pos: Array[Vector3] = []   ## model space, as authored in the GLB
var wheel_radius := 0.32
var car_length := 4.4
var lights_on := true            ## headlights (and pop-ups) on
var track_extra := 0.0            ## m per side added to the authored track (stance)

var _model: Node3D
var _paint: ShaderMaterial
var _wheel_nodes: Array[Node3D] = []
var _wheel_steer: Array[Node3D] = []
var _rims: Dictionary = {}       ## index -> Mesh
var _tire_mesh: Mesh
var _disc_mesh: Mesh
var _caliper_mesh: Mesh
var _glass_mat: ShaderMaterial
var _rim_mat: StandardMaterial3D
var _caliper_mat: StandardMaterial3D
var _neon: Array[OmniLight3D] = []
var _neon_strip: MeshInstance3D
var _head_lights: Array[SpotLight3D] = []
var _tail_mat: StandardMaterial3D
var _head_mat: StandardMaterial3D
var _smoke: Array[GPUParticles3D] = []
var _flame: GPUParticles3D
var _nos_flame: GPUParticles3D
var _empties := {}
var _car_id := ""
var _popups: Array[Node3D] = []
var _popup_t := 1.0
var _smoke_grad: Gradient
var _neon_mode := 0
var _neon_t := 0.0
var _camber := 0.0               ## radians, visual only
var _head_col := Color(0.9, 0.93, 1.0)
var _smoke_preview := 0.0
## Garage showroom: accumulated wheel rotation (rad) and front steer while no car is attached.
var showroom_spin := 0.0
var showroom_steer := 0.0


func set_config(cfg: Dictionary) -> void:
	config = cfg.duplicate(true)
	if cfg.get("car", "") != _car_id:
		_load_model(cfg["car"])
	_apply()


func _load_model(id: String) -> void:
	_car_id = id
	if _model:
		_model.queue_free()
	_wheel_nodes.clear()
	_wheel_steer.clear()
	_rims.clear()
	_neon.clear()
	_head_lights.clear()
	_smoke.clear()
	_empties.clear()
	_popups.clear()
	var path := "res://assets/cars/%s/%s.glb" % [id, id]
	if ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		_model = scene.instantiate()
	else:
		_model = _placeholder()
	_model.name = "Model"
	# GLB cars face +Z (glTF frame, docs/car-contract.md); the game drives toward -Z.
	_model.rotation.y = PI
	add_child(_model)
	_paint = ShaderMaterial.new()
	_paint.shader = PAINT
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = GLASS
	_rim_mat = StandardMaterial3D.new()
	_rim_mat.metallic = 0.9
	_rim_mat.roughness = 0.22
	_caliper_mat = StandardMaterial3D.new()
	_caliper_mat.roughness = 0.35
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.35, 0.0, 0.0)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.05, 0.03)
	_tail_mat.emission_energy_multiplier = 2.0
	_head_mat = StandardMaterial3D.new()
	_head_mat.albedo_color = Color(0.9, 0.92, 1.0)
	_head_mat.emission_enabled = true
	_head_mat.emission = Color(0.85, 0.9, 1.0)
	_head_mat.emission_energy_multiplier = 6.0
	_head_mat.roughness = 0.05
	# Walk the model: assign materials by name, collect empties and templates.
	var aabb := AABB()
	var first := true
	for n in _model.find_children("*", "", true, false):
		var nm := String(n.name)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s)
				var mname := mat.resource_name if mat else ""
				var repl := _material_for(mname, mat)
				if repl:
					mi.set_surface_override_material(s, repl)
			if nm == "body" or nm.begins_with("body"):
				var bb := mi.get_aabb()
				aabb = bb if first else aabb.merge(bb)
				first = false
		_empties[nm] = n
	# Wheel templates.
	if _empties.has("tire"):
		_tire_mesh = (_empties["tire"] as MeshInstance3D).mesh
		(_empties["tire"] as Node3D).visible = false
	for k in 6:
		var rn := "rim_%d" % k
		if _empties.has(rn):
			_rims[k] = (_empties[rn] as MeshInstance3D).mesh
			(_empties[rn] as Node3D).visible = false
	for tn in ["brake_disc", "caliper"]:
		if _empties.has(tn):
			(_empties[tn] as Node3D).visible = false
	if _empties.has("brake_disc"):
		_disc_mesh = (_empties["brake_disc"] as MeshInstance3D).mesh
	if _empties.has("caliper"):
		_caliper_mesh = (_empties["caliper"] as MeshInstance3D).mesh
	if not first:
		car_length = aabb.size.z
		_paint.set_shader_parameter("car_len", aabb.size.z)
		_paint.set_shader_parameter("car_h", aabb.size.y)
		_glass_mat.set_shader_parameter("car_len", aabb.size.z)
		_glass_mat.set_shader_parameter("roof_y", aabb.end.y)
	for pn in ["popup_L", "popup_R"]:
		if _empties.has(pn):
			_popups.append(_empties[pn] as Node3D)
	# Wheels: an assembly under each wheel empty: steer pivot -> spin -> tyre+rim.
	wheel_positions.clear()
	_model_wheel_pos.clear()
	_base_wheel_pos.clear()
	for i in 4:
		var e: Node3D = _empties.get(WHEELS[i])
		var pos: Vector3 = e.position if e else [Vector3(0.78, 0.32, 1.3), Vector3(-0.78, 0.32, 1.3), Vector3(0.78, 0.32, -1.25), Vector3(-0.78, 0.32, -1.25)][i]
		if e:
			for c in e.get_children():
				c.queue_free()
		_base_wheel_pos.append(pos)
		_model_wheel_pos.append(pos)
		wheel_positions.append(Vector3(-pos.x, pos.y, -pos.z))
		var pivot := Node3D.new()
		pivot.name = "wheel_pivot_%d" % i
		pivot.position = pos
		_model.add_child(pivot)
		var spin := Node3D.new()
		spin.name = "spin"
		pivot.add_child(spin)
		var right_side: bool = pos.x < 0.0   # left is +X in the model frame; mirror the right side
		if _tire_mesh:
			var t := MeshInstance3D.new()
			t.mesh = _tire_mesh
			t.name = "tire"
			if right_side:
				t.scale.x = -1.0
			spin.add_child(t)
		var rim := MeshInstance3D.new()
		rim.name = "rim"
		rim.material_override = _rim_mat
		if right_side:
			rim.scale.x = -1.0
		spin.add_child(rim)
		if _disc_mesh:
			var d := MeshInstance3D.new()
			d.mesh = _disc_mesh
			if right_side:
				d.scale.x = -1.0
			spin.add_child(d)
		if _caliper_mesh:
			var c := MeshInstance3D.new()
			c.mesh = _caliper_mesh
			c.material_override = _caliper_mat
			if right_side:
				c.scale.x = -1.0
			pivot.add_child(c)
		_wheel_steer.append(pivot)
		_wheel_nodes.append(spin)
	if _empties.has("wheel_FL"):
		wheel_radius = maxf(0.25, (_empties["wheel_FL"] as Node3D).position.y)
	if not _tire_mesh:
		_placeholder_wheels()
	_build_lights()
	_build_fx()
	if car:
		car.call("set_wheels", wheel_positions, wheel_radius)


func _material_for(mname: String, orig: Material) -> Material:
	var m := mname.to_lower()
	if m.begins_with("paint"):
		return _paint
	if m.begins_with("glass"):
		return _glass_mat
	if m.begins_with("rim"):
		return _rim_mat
	if m.begins_with("caliper"):
		return _caliper_mat
	if m.begins_with("taillight"):
		return _tail_mat
	if m.begins_with("headlight"):
		return _head_mat
	return null


func _apply() -> void:
	var cfg := config
	# Body kit: show exactly one variant per slot.
	var vis: Dictionary = cfg.get("vis", {})
	for slot in SLOTS:
		var pre: String = SLOTS[slot]
		var want := int(vis.get(slot, 0))
		for k in 8:
			var n: Node3D = _empties.get(pre + str(k))
			if n:
				n.visible = k == want
	# Paint.
	var fin: Array = CarStats.FINISHES[clampi(int(cfg.get("finish", 1)), 0, CarStats.FINISHES.size() - 1)]
	_paint.set_shader_parameter("base_color", Color(cfg.get("paint", "#cccccc")))
	_paint.set_shader_parameter("roughness_base", fin[1])
	_paint.set_shader_parameter("metallic_base", fin[2])
	_paint.set_shader_parameter("flake", fin[3])
	_paint.set_shader_parameter("pearl", fin[4])
	_paint.set_shader_parameter("pearl_color", Color(cfg.get("vinyl_color2", "#00e5ff")))
	_paint.set_shader_parameter("vinyl", int(cfg.get("vinyl", 0)))
	_paint.set_shader_parameter("vinyl_a", Color(cfg.get("vinyl_color", "#d4ff1f")))
	_paint.set_shader_parameter("vinyl_b", Color(cfg.get("vinyl_color2", "#00e5ff")))
	_paint.set_shader_parameter("stickers", int(cfg.get("stickers", 0)))
	# Glass: tint, windshield sun strip, rear-window graphic.
	var tint := Color(CarStats.WINDOW_TINTS[clampi(int(cfg.get("tint", 1)), 0, CarStats.WINDOW_TINTS.size() - 1)])
	_glass_mat.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b, 0.55 + 0.1 * int(cfg.get("tint", 1))))
	_glass_mat.set_shader_parameter("sun_strip", int(cfg.get("sun_strip", 0)))
	_glass_mat.set_shader_parameter("sun_color", Color(cfg.get("sun_color", "#101014")))
	_glass_mat.set_shader_parameter("decal", int(cfg.get("window_decal", 0)))
	_glass_mat.set_shader_parameter("decal_color", Color(cfg.get("vinyl_color", "#d4ff1f")))
	# Lamps.
	var hl: Array = CarStats.HEADLIGHTS[clampi(int(cfg.get("headlight", 0)), 0, CarStats.HEADLIGHTS.size() - 1)]
	_head_col = Color(hl[1])
	_head_mat.albedo_color = _head_col.lerp(Color.WHITE, 0.3)
	_head_mat.emission = _head_col
	for l in _head_lights:
		l.light_color = _head_col
	var smoked := int(cfg.get("taillight", 0)) == 1
	var tl: Array = CarStats.TAILLIGHTS[1 if smoked else 0]
	_tail_mat.albedo_color = Color(0.06, 0.01, 0.012) if smoked else Color(0.35, 0.0, 0.0)
	_tail_mat.emission = Color(tl[1])
	# Tyre smoke colour.
	if _smoke_grad:
		var sc := Color(cfg.get("smoke", "#e8e8ee"))
		var dark := sc.get_luminance() < 0.3
		_smoke_grad.set_color(0, Color(sc.r, sc.g, sc.b, 0.6 if dark else 0.42))
		_smoke_grad.set_color(1, Color(sc.r * 0.85, sc.g * 0.85, sc.b * 0.85, 0.0))
	# Wheel stance: widebody track + offset (physics too), camber (visual).
	track_extra = float(CarStats.WIDEBODY_TRACK[clampi(int(vis.get("widebody", 0)), 0, 2)]) \
		+ float(CarStats.OFFSET[clampi(int(cfg.get("offset", 0)), 0, CarStats.OFFSET.size() - 1)])
	_camber = deg_to_rad(float(CarStats.CAMBER[clampi(int(cfg.get("camber", 0)), 0, CarStats.CAMBER.size() - 1)]))
	_apply_stance()
	# Rims.
	_rim_mat.albedo_color = Color(cfg.get("rim_color", "#c8ccd2"))
	_caliper_mat.albedo_color = Color(cfg.get("caliper", "#d01a1a"))
	var rim_i := int(vis.get("rim", 0))
	for spin in _wheel_nodes:
		var rim: MeshInstance3D = spin.get_node_or_null("rim")
		if rim and _rims.has(rim_i):
			rim.mesh = _rims[rim_i]
		elif rim and not _rims.is_empty():
			rim.mesh = _rims.values()[0]
	# Underglow.
	var neon_on := int(cfg.get("neon", 0)) > 0
	_neon_mode = int(cfg.get("neon_mode", 0))
	var nc := Color(cfg.get("neon_color", "#00e5ff"))
	for l in _neon:
		l.visible = neon_on
		l.light_color = nc
	if _neon_strip:
		_neon_strip.visible = neon_on
		var m := _neon_strip.material_override as StandardMaterial3D
		m.emission = nc
	# Ride height (visual only in garage; physics uses stats).
	if _model:
		_model.position.y = -float(cfg.get("ride", 0.0)) * 0.06


func _apply_stance() -> void:
	if _base_wheel_pos.size() < 4:
		return
	wheel_positions.clear()
	for i in 4:
		var b := _base_wheel_pos[i]
		var p := Vector3(b.x + signf(b.x) * track_extra, b.y, b.z)
		_model_wheel_pos[i] = p
		wheel_positions.append(Vector3(-p.x, p.y, -p.z))
		if i < _wheel_steer.size():
			var pivot := _wheel_steer[i]
			pivot.position = p
			pivot.rotation.z = signf(p.x) * _camber   # top of the wheel leans inboard
		if i < _smoke.size():
			_smoke[i].position = p + Vector3(0, -wheel_radius + 0.15, 0)
	if car:
		car.call("set_wheels", wheel_positions, wheel_radius)


func _build_lights() -> void:
	for side in [-1.0, 1.0]:
		var hl := SpotLight3D.new()
		hl.light_color = Color(0.9, 0.93, 1.0)
		hl.light_energy = 6.0
		hl.spot_range = 55.0
		hl.spot_angle = 26.0
		hl.spot_attenuation = 0.7
		hl.shadow_enabled = side < 0
		hl.light_volumetric_fog_energy = 1.6
		var e: Node3D = _empties.get("headlight_L" if side < 0 else "headlight_R")
		hl.position = e.position if e else Vector3(side * 0.6, 0.65, -car_length * 0.5)
		hl.rotation = Vector3(-0.06, PI, 0)   # model +Z is the front
		_model.add_child(hl)
		_head_lights.append(hl)
	# Underglow: two lights + an emissive strip under the sills.
	var ue: Node3D = _empties.get("underglow")
	var base: Vector3 = ue.position if ue else Vector3(0, 0.15, 0)
	for z in [-1.1, 1.1]:
		var l := OmniLight3D.new()
		l.omni_range = 3.4
		l.light_energy = 3.0
		l.position = base + Vector3(0, -0.02, z)
		l.visible = false
		l.shadow_enabled = false
		_model.add_child(l)
		_neon.append(l)
	_neon_strip = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 0.02, car_length * 0.65)
	_neon_strip.mesh = bm
	var nm := StandardMaterial3D.new()
	nm.albedo_color = Color.BLACK
	nm.emission_enabled = true
	nm.emission_energy_multiplier = 5.0
	_neon_strip.material_override = nm
	_neon_strip.position = base + Vector3(0, -0.05, 0)
	_neon_strip.visible = false
	_model.add_child(_neon_strip)


func _build_fx() -> void:
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.direction = Vector3(0, 1, 0.3)
	smoke_mat.spread = 40.0
	smoke_mat.initial_velocity_min = 0.5
	smoke_mat.initial_velocity_max = 2.0
	smoke_mat.gravity = Vector3(0, 0.6, 0)
	smoke_mat.damping_min = 0.8
	smoke_mat.damping_max = 1.4
	smoke_mat.scale_min = 0.8
	smoke_mat.scale_max = 1.6
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35))
	curve.add_point(Vector2(1, 2.6))
	var ct := CurveTexture.new()
	ct.curve = curve
	smoke_mat.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(0.85, 0.85, 0.9, 0.42))
	grad.set_color(1, Color(0.7, 0.7, 0.75, 0.0))
	_smoke_grad = grad
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	smoke_mat.color_ramp = gt
	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = _soft_dot()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	qm.proximity_fade_enabled = true
	qm.proximity_fade_distance = 0.6
	quad.material = qm
	for i in 4:
		var p := GPUParticles3D.new()
		p.amount = 70
		p.lifetime = 1.8
		p.emitting = false
		p.local_coords = false
		p.process_material = smoke_mat
		p.draw_pass_1 = quad
		p.position = _model_wheel_pos[i] + Vector3(0, -wheel_radius + 0.15, 0)
		p.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 10, 24))
		_model.add_child(p)
		_smoke.append(p)
	# Exhaust: backfire flame and nitrous blue flame.
	var ex: Node3D = _empties.get("exhaust_tip")
	var ex_pos: Vector3 = ex.position if ex else Vector3(0.45, 0.3, car_length * 0.5)
	_flame = _make_flame(Color(1.0, 0.55, 0.15), ex_pos, 14)
	_nos_flame = _make_flame(Color(0.35, 0.6, 1.0), ex_pos, 40)


func _make_flame(col: Color, pos: Vector3, amount: int) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, -1)   # model -Z is the rear
	pm.spread = 8.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 7.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.3
	pm.scale_max = 0.6
	var grad := Gradient.new()
	grad.set_color(0, Color(col.r * 4.0, col.g * 4.0, col.b * 4.0, 1.0))
	grad.set_color(1, Color(col.r, col.g * 0.5, col.b, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.12
	p.emitting = false
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	q.material = m
	p.draw_pass_1 = q
	p.position = pos
	_model.add_child(p)
	return p


static var _dot_tex: Texture2D
static func _soft_dot() -> Texture2D:
	if _dot_tex:
		return _dot_tex
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex


func backfire() -> void:
	if _flame:
		_flame.restart()
		_flame.emitting = true


func _process(delta: float) -> void:
	_animate_lamps(delta)
	if car == null or not is_instance_valid(car):
		return
	var steer_a: float = car.get("steer_angle")
	var spin: Array = car.get("wheel_spin")
	var comp: Array = car.get("wheel_compress")
	var slip: Array = car.get("wheel_slip")
	var contact: Array = car.get("wheel_contact")
	for i in 4:
		var pivot := _wheel_steer[i]
		pivot.position = _model_wheel_pos[i] + Vector3(0, float(comp[i]), 0)
		pivot.rotation.y = -steer_a if i < 2 else 0.0
		_wheel_nodes[i].rotation.x = float(spin[i])
		var s: float = slip[i]
		_smoke[i].emitting = contact[i] and s > 0.35
		_smoke[i].amount_ratio = clampf(s, 0.2, 1.0)
	_nos_flame.emitting = car.get("nos_active")
	var braking: bool = float(car.get("brake")) > 0.1
	_tail_mat.emission_energy_multiplier = 7.0 if braking else 2.0


## Garage: rear tyres smoke for a moment (colour preview).
func preview_smoke(seconds: float) -> void:
	_smoke_preview = seconds


## Pop-up headlights follow lights_on; underglow modes; headlight on/off; smoke preview.
func _animate_lamps(delta: float) -> void:
	if car == null and _smoke.size() == 4:
		_smoke_preview = maxf(0.0, _smoke_preview - delta)
		for i in [2, 3]:
			_smoke[i].emitting = _smoke_preview > 0.0
	if car == null:
		for i in mini(_wheel_nodes.size(), _wheel_steer.size()):
			_wheel_nodes[i].rotation.x = showroom_spin
			_wheel_steer[i].rotation.y = -showroom_steer if i < 2 else 0.0
	var want := 1.0 if lights_on else 0.0
	if not is_equal_approx(_popup_t, want):
		_popup_t = move_toward(_popup_t, want, delta / 0.45)
	var a := -deg_to_rad(POPUP_ANGLE) * smoothstep(0.0, 1.0, _popup_t)
	for p in _popups:
		p.rotation.x = a
	# pop-up lamps only shine once they are up
	var lamp := _popup_t if not _popups.is_empty() else want
	for l in _head_lights:
		l.visible = lamp > 0.9
	if _head_mat:
		_head_mat.emission_energy_multiplier = lerpf(0.15, 6.0, lamp)
	if _neon.is_empty() or not _neon[0].visible:
		return
	_neon_t += delta
	var e0 := 3.0
	var e1 := 3.0
	var se := 5.0
	match _neon_mode:
		1:   # pulse: breathe in and out
			var k := 0.5 + 0.5 * sin(_neon_t * 3.2)
			e0 = 0.6 + 3.2 * k
			e1 = e0
			se = 1.0 + 5.5 * k
		2:   # chase: light runs front <-> back
			var k := 0.5 + 0.5 * sin(_neon_t * 7.0)
			e0 = 0.3 + 4.2 * k
			e1 = 0.3 + 4.2 * (1.0 - k)
			se = 3.0 + 3.0 * absf(sin(_neon_t * 14.0))
	_neon[0].light_energy = e0
	if _neon.size() > 1:
		_neon[1].light_energy = e1
	if _neon_strip:
		(_neon_strip.material_override as StandardMaterial3D).emission_energy_multiplier = se


# --------------------------------------------------------------------------------------
# Placeholder (until the Blender models exist)
# --------------------------------------------------------------------------------------

func _placeholder() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.name = "body"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lower := BoxMesh.new()
	lower.size = Vector3(1.78, 0.55, 4.3)
	var upper := BoxMesh.new()
	upper.size = Vector3(1.45, 0.45, 2.0)
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lower.get_mesh_arrays())
	var pm := StandardMaterial3D.new()
	pm.resource_name = "Paint"
	am.surface_set_material(0, pm)
	body.mesh = am
	body.position.y = 0.55
	root.add_child(body)
	var cab := MeshInstance3D.new()
	cab.name = "body_cab"
	var am2 := ArrayMesh.new()
	am2.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, upper.get_mesh_arrays())
	var gm := StandardMaterial3D.new()
	gm.resource_name = "Glass"
	am2.surface_set_material(0, gm)
	cab.mesh = am2
	cab.position = Vector3(0, 1.05, 0.2)
	root.add_child(cab)
	for i in 4:
		var e := Node3D.new()
		e.name = WHEELS[i]
		e.position = [Vector3(-0.78, 0.32, -1.3), Vector3(0.78, 0.32, -1.3), Vector3(-0.78, 0.32, 1.25), Vector3(0.78, 0.32, 1.25)][i]
		root.add_child(e)
	return root


func _placeholder_wheels() -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = wheel_radius
	cm.bottom_radius = wheel_radius
	cm.height = 0.24
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.05, 0.05, 0.05)
	for spin in _wheel_nodes:
		var t := MeshInstance3D.new()
		t.mesh = cm
		t.material_override = tm
		t.rotation.z = PI * 0.5
		spin.add_child(t)
