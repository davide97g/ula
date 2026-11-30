extends Node
## Vehicle factory: every car in ULA is a real car.gd RigidBody (raycast suspension), so any of
## them can be stolen and driven. Two looks:
##  - sport: the ten street cars of Vicenza Underground (CarVisual, CarStats)
##  - civil: the traffic fleet models (hatch, kei, minivan, taxi, truck…) from traffic.gd,
##    on a soft, slow car.gd setup; "police" is a hatch/taxi in white-blue with a light bar.
##
##   var v := Vehicles.new(); add_child(v); var car := v.make("hatch", xf)

const Car := preload("res://scripts/car/car.gd")
const CarVisual := preload("res://scripts/car/car_visual.gd")
const CarStats := preload("res://scripts/car/car_stats.gd")
const TrafficLib := preload("res://scripts/world/traffic.gd")
const UiTheme := preload("res://scripts/ui/ui_theme.gd")

const SPORT := ["rs3", "m3e46", "giulia", "rs6", "m5", "g63", "granturismo", "p911", "f8", "huracan"]
const CIVIL := ["hatch", "hatch", "hatch", "kei", "minivan", "minivan", "taxi", "truck"]
## Civil cars: [torque Nm, top gear ratio scale, grip]
const CIVIL_TUNE := {
	"kei": [150.0, 1.0, 0.92], "hatch": [210.0, 1.0, 0.95], "taxi": [250.0, 1.0, 0.95],
	"minivan": [260.0, 1.05, 0.9], "truck": [700.0, 1.4, 0.85], "police": [330.0, 1.0, 1.05],
	"garbage": [600.0, 1.5, 0.85], "bus": [1200.0, 1.6, 0.85],
}
## Italian-ish civilian palette (silver, white, grey, black, dark blue, red, bottle green).
const CIVIL_PAINT := ["#c9ccd1", "#eeeeec", "#8a8f96", "#141518", "#1f2c4d", "#a51f24", "#2b4a36",
	"#d8cdb4", "#5b6470", "#7a1d2a", "#e6e2d6", "#2c5f8f"]

var _lib: Node
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_lib = TrafficLib.new()
	_lib.name = "TrafficLib"
	add_child(_lib)     # track == null: _ready only seeds its rng
	_lib._make_shared()


## kind: a SPORT id, a CIVIL kind, or "police".
func make(kind: String, xf: Transform3D, parent: Node) -> RigidBody3D:
	var c: RigidBody3D = Car.new()
	c.set_meta("kind", kind)
	c.collision_layer = 2
	c.collision_mask = 1 | 2
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	if kind in SPORT:
		var cfg := CarStats.default_config(kind)
		var cols: Array = CarStats.CARS[kind]["colors"]
		cfg["paint"] = cols[_rng.randi() % cols.size()]
		cfg["vis"]["rim"] = _rng.randi_range(0, 5)
		c.apply_stats(CarStats.compute(cfg))
		bs.size = Vector3(1.8, 0.75, 4.3)
		shape.position = Vector3(0, 0.68, 0)
		shape.shape = bs
		c.add_child(shape)
		var vis: Node3D = CarVisual.new()
		vis.car = c
		vis.name = "Visual"
		c.add_child(vis)
		parent.add_child(c)
		vis.set_config(cfg)
		vis.lights_on = false
		c.set_wheels(vis.wheel_positions, vis.wheel_radius)
		c.set_meta("label", str(CarStats.CARS[kind]["name"]))
		c.set_meta("value", 2500)
	else:
		var model_kind := kind
		if kind == "police":
			model_kind = "taxi"
		var spec: Dictionary = TrafficLib.KINDS[model_kind]
		var tune: Array = CIVIL_TUNE.get(kind, CIVIL_TUNE["hatch"])
		var cfg := CarStats.default_config("rs3")
		cfg["perf"] = {}
		var st := CarStats.compute(cfg)
		st["name"] = model_kind
		st["mass"] = float(spec["mass"]) * (1.0 if kind != "police" else 0.95)
		st["torque"] = float(tune[0])
		st["drive"] = 0 if kind != "police" else 1
		st["redline"] = 6200.0
		st["peak_rpm"] = 4000.0
		st["grip"] = float(tune[2])
		st["boost_gain"] = 0.0
		st["nos_capacity"] = 0.0
		st["ability"] = ""
		st["rear_grip"] = 1.05
		st["drift"] = 0.25
		st["steer"] = 0.62 if spec["len"] < 6.0 else 0.5
		var gs: Array = []
		for g in (st["gears"] as Array).slice(0, 5):
			gs.append(float(g) * float(tune[1]))
		st["gears"] = gs
		c.apply_stats(st)
		bs.size = Vector3(float(spec["w"]), float(spec["h"]) * 0.55, float(spec["len"]))
		shape.position = Vector3(0, float(spec["h"]) * 0.42, 0)
		shape.shape = bs
		c.add_child(shape)
		var m: Dictionary = _lib._make_model(model_kind)
		var model: Node3D = m["node"]
		model.rotation.y = PI
		model.position.z = float(spec["cz"])
		c.add_child(model)
		var body_mi: MeshInstance3D = m["body"]
		if body_mi:
			body_mi.set_instance_shader_parameter("head", 0.0)
			if kind == "police":
				body_mi.set_instance_shader_parameter("paint", Color("#f2f3f5"))
				body_mi.set_instance_shader_parameter("livery", Color("#1d3f9a"))
				body_mi.set_instance_shader_parameter("emis", Color(0, 0, 0, 0))
			elif kind == "taxi":
				body_mi.set_instance_shader_parameter("paint", Color("#f2f2ef"))
				body_mi.set_instance_shader_parameter("livery", Color("#f2f2ef"))
			elif model_kind in ["hatch", "kei", "minivan"]:
				var p := Color(CIVIL_PAINT[_rng.randi() % CIVIL_PAINT.size()])
				body_mi.set_instance_shader_parameter("paint", p)
		if kind == "police":
			_police_dress(c, spec)
		c.set_meta("body_mi", body_mi)
		c.set_meta("wheels", m["wheels"])
		c.set_meta("steer_piv", m["steer"])
		parent.add_child(c)
		# wheels at the model's axles (body frame, -Z forward)
		var wb := float(spec["wheelbase"]) * 0.5
		var tr := float(spec["w"]) * 0.5 - 0.18
		var r := float(spec["r"])
		var wp: Array[Vector3] = [Vector3(-tr, r, -wb), Vector3(tr, r, -wb), Vector3(-tr, r, wb), Vector3(tr, r, wb)]
		c.set_wheels(wp, r)
		var spin := CivilWheels.new()
		spin.car = c
		spin.name = "CivilWheels"
		c.add_child(spin)
		c.set_meta("label", {"hatch": "Utilitaria", "kei": "Citycar", "minivan": "Monovolume", "taxi": "Taxi",
			"truck": "Furgone", "police": "Volante", "garbage": "Camion rifiuti", "bus": "Autobus"}.get(kind, kind))
		c.set_meta("value", 300 if kind != "police" else 0)
	c.reset_to(xf)
	return c


func _police_dress(c: RigidBody3D, spec: Dictionary) -> void:
	var bar := Node3D.new()
	bar.name = "LightBar"
	bar.position = Vector3(0, float(spec["h"]) + 0.04, 0.1)
	c.add_child(bar)
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 0.12, 0.28)
	base.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.1, 0.12)
	base.material_override = mat
	bar.add_child(base)
	for side in [-1.0, 1.0]:
		var lamp := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.46, 0.13, 0.26)
		lamp.mesh = lm
		var em := StandardMaterial3D.new()
		em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		em.albedo_color = Color(0.15, 0.35, 1.0)
		lamp.material_override = em
		lamp.position = Vector3(0.29 * side, 0.02, 0)
		lamp.name = "Lamp%d" % (0 if side < 0 else 1)
		bar.add_child(lamp)
	var flash := OmniLight3D.new()
	flash.name = "Flash"
	flash.light_color = Color(0.2, 0.4, 1.0)
	flash.omni_range = 9.0
	flash.light_energy = 0.0
	flash.position = Vector3(0, 0.3, 0)
	bar.add_child(flash)
	for side in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "POLIZIA LOCALE"
		l.font = UiTheme.title_font()
		l.font_size = 44
		l.pixel_size = 0.004
		l.modulate = Color("#1d3f9a")
		l.outline_size = 0
		l.double_sided = false
		l.position = Vector3(float(spec["w"]) * 0.5 * side + 0.01 * side, float(spec["h"]) * 0.48, 0.2)
		l.rotation.y = PI / 2.0 * side
		c.add_child(l)
	var siren := PoliceLights.new()
	siren.name = "PoliceLights"
	siren.bar = bar
	c.add_child(siren)


## Spins/steers the traffic-model wheels from car.gd's state.
class CivilWheels extends Node:
	var car: RigidBody3D
	func _process(_d: float) -> void:
		if car == null:
			return
		var ws: Array = car.get_meta("wheels", [])
		for i in ws.size():
			var w: MeshInstance3D = ws[i]
			if is_instance_valid(w) and i < car.wheel_spin.size():
				w.rotation.x = -car.wheel_spin[i]
		for p: Node3D in car.get_meta("steer_piv", []):
			if is_instance_valid(p):
				p.rotation.y = car.steer_angle


## Blue strobes while `on`.
class PoliceLights extends Node:
	var bar: Node3D
	var on := false
	var _t := 0.0
	func _process(d: float) -> void:
		if bar == null:
			return
		_t += d
		var a := on and fmod(_t, 0.5) < 0.25
		var b := on and not a
		var l0 := bar.get_node("Lamp0") as MeshInstance3D
		var l1 := bar.get_node("Lamp1") as MeshInstance3D
		(l0.material_override as StandardMaterial3D).albedo_color = Color(0.2, 0.45, 1.0) * (3.0 if a else 0.35)
		(l1.material_override as StandardMaterial3D).albedo_color = Color(0.2, 0.45, 1.0) * (3.0 if b else 0.35)
		(bar.get_node("Flash") as OmniLight3D).light_energy = (2.5 if (a or b) and fmod(_t, 0.25) < 0.12 else 0.0)
