extends Node3D
## Drift judging zones ("clip"): glowing rings on the inside of every real corner, placed at
## the apex near the kerb. Sliding through a ring while drifting adds points to the chain
## and bumps the multiplier; each ring scores once per lap and goes dark after it.
## Built from the track's signed curvature (track.curv, + = right turn).

const MIN_CURV := 1.0 / 70.0       ## corners tighter than a 70 m radius get a zone
const RADIUS := 3.2                ## m, scoring radius around the ring centre
const BONUS := 900.0

var track: Node3D
var drifter: Node
var car: RigidBody3D
var hud: CanvasLayer
var zones: Array = []              ## {pos, mat, done, idx}
var _t := 0.0


func setup(t: Node3D, d: Node, c: RigidBody3D, h: CanvasLayer) -> void:
	track = t
	drifter = d
	car = c
	hud = h
	var curv: PackedFloat32Array = track.get("curv")
	var pts: Array = track.get("pts")
	var rights: Array = track.get("rights")
	var half_w: Array = track.get("half_w")
	var m := pts.size()
	var last := -999
	for i in m:
		var c0 := absf(curv[i])
		if c0 < MIN_CURV:
			continue
		var peak := true
		for k in range(-12, 13):
			if absf(curv[(i + k + m) % m]) > c0:
				peak = false
				break
		if not peak or i - last < 30:
			continue
		last = i
		var side := signf(curv[i])        # inside of a right turn is to the right
		var p: Vector3 = pts[i] + rights[i] * side * (float(half_w[i]) - 2.4)
		_make_zone(p, i)


func _make_zone(p: Vector3, idx: int) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.0
	tm.outer_radius = 2.25
	tm.rings = 48
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.BLACK
	mat.emission_enabled = true
	mat.emission = Color("#c8ff1a")
	mat.emission_energy_multiplier = 4.0
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = p + Vector3.UP * 0.04
	ring.scale = Vector3(1, 0.15, 1)
	add_child(ring)
	# Short post with a chevron at the apex so the zone reads from a distance.
	var post := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 1.4, 0.12)
	post.mesh = bm
	post.material_override = mat
	post.position = p + Vector3.UP * 0.7
	add_child(post)
	var lbl := Label3D.new()
	lbl.text = "CLIP"
	lbl.font_size = 64
	lbl.pixel_size = 0.012
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.modulate = Color("#c8ff1a") * 2.0
	lbl.shaded = false
	lbl.position = p + Vector3.UP * 1.8
	add_child(lbl)
	zones.append({"pos": p, "mat": mat, "lbl": lbl, "done": false, "idx": idx})


## Called every physics tick while racing; lap_idx = player's current sample index.
func update(delta: float, lap_idx: int) -> void:
	_t += delta
	if car == null or not is_instance_valid(car):
		return
	var cp := car.global_position
	var m: int = (track.get("pts") as Array).size()
	for z in zones:
		var mat: StandardMaterial3D = z["mat"]
		if z["done"]:
			# re-arm once the car is half a lap away
			var gap := absi(lap_idx - int(z["idx"]))
			if mini(gap, m - gap) > m / 2 - 10:
				z["done"] = false
				mat.emission = Color("#c8ff1a")
				(z["lbl"] as Label3D).modulate = Color("#c8ff1a") * 2.0
			continue
		mat.emission_energy_multiplier = 3.0 + 1.5 * sin(_t * 6.0)
		var p: Vector3 = z["pos"]
		if Vector2(cp.x - p.x, cp.z - p.z).length() > RADIUS:
			continue
		if not bool(car.get("drifting")):
			continue
		z["done"] = true
		mat.emission = Color(0.25, 0.25, 0.3)
		mat.emission_energy_multiplier = 1.0
		(z["lbl"] as Label3D).modulate = Color(1, 1, 1, 0.15)
		var deg := rad_to_deg(absf(float(car.get("drift_angle"))))
		var pts := BONUS * clampf(deg / 35.0, 0.6, 2.0)
		drifter.call("clip_bonus", pts)
		Input.start_joy_vibration(0, 0.4, 0.2, 0.15)
