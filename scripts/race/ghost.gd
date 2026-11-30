extends Node3D
## Ghost of the player's best lap on a track. Records the player car's transform at 20 Hz
## during every timed lap; a lap faster than the stored one becomes the new ghost and is saved
## to user://ghosts/<track>.ghost (with the car config, so the ghost looks like the car that
## set it). During a lap the stored ghost replays in step with the lap timer as a translucent
## car without collisions or lights.
##
## Owner (race.gd): setup(track_id, player); begin(race_time) at each lap start,
## lap_done(lap_time) at each lap end, invalidate() on a reset, update(race_time) every tick.

const CarVisual := preload("res://scripts/car/car_visual.gd")
const HZ := 20.0
const STRIDE := 7                 ## x, y, z, qx, qy, qz, qw

var track_id := ""
var player: RigidBody3D
var best_time := 0.0              ## s, 0 = no ghost yet
var _best := PackedFloat32Array()
var _best_cfg := {}
var player_cfg := {}              ## the car driving now (saved with a new ghost)
var _rec := PackedFloat32Array()
var _rec_on := false
var _rec_valid := false
var _t0 := 0.0
var _next := 0.0
var _vis: Node3D
var _geo: Array = []


static func path_for(id: String) -> String:
	return "user://ghosts/%s.ghost" % id


static func stored_time(id: String) -> float:
	var f := FileAccess.open(path_for(id), FileAccess.READ)
	if f == null:
		return 0.0
	var d: Variant = f.get_var()
	return float((d as Dictionary).get("time", 0.0)) if d is Dictionary else 0.0


func setup(id: String, p: RigidBody3D, cfg: Dictionary) -> void:
	track_id = id
	player = p
	player_cfg = cfg
	_best_cfg = cfg
	var f := FileAccess.open(path_for(id), FileAccess.READ)
	if f:
		var d: Variant = f.get_var()
		if d is Dictionary and (d as Dictionary).has("frames"):
			_best = d["frames"]
			best_time = float(d.get("time", 0.0))
			_best_cfg = d.get("cfg", cfg)
	_make_visual()


func _make_visual() -> void:
	if _vis:
		_vis.queue_free()
	_vis = CarVisual.new()
	add_child(_vis)
	_vis.set_config(_best_cfg)
	_vis.set("lights_on", false)
	_geo = _vis.find_children("*", "GeometryInstance3D", true, false)
	for n in _geo:
		var g := n as GeometryInstance3D
		g.transparency = 0.6
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in _vis.find_children("*", "Light3D", true, false):
		(n as Light3D).visible = false
	for n in _vis.find_children("*", "GPUParticles3D", true, false):
		(n as Node3D).visible = false
	_vis.visible = false


func begin(race_time: float) -> void:
	_rec = PackedFloat32Array()
	_rec_on = true
	_rec_valid = true
	_t0 = race_time
	_next = race_time


func invalidate() -> void:
	_rec_valid = false


## Returns true when this lap became the new ghost.
func lap_done(lap_time: float) -> bool:
	var better := _rec_on and _rec_valid and _rec.size() > STRIDE * 40 and (best_time <= 0.0 or lap_time < best_time)
	if better:
		_best = _rec
		best_time = lap_time
		_best_cfg = player_cfg.duplicate(true)
		var test := "--autodrive" in OS.get_cmdline_user_args()
		if not test:
			DirAccess.make_dir_recursive_absolute("user://ghosts")
		var f := FileAccess.open(path_for(track_id), FileAccess.WRITE) if not test else null
		if f:
			f.store_var({"time": best_time, "frames": _best, "cfg": _best_cfg})
		_make_visual()
		print("[ghost] %s new best %.2f s (%d frames)" % [track_id, best_time, _best.size() / STRIDE])
	_rec_on = false
	return better


func update(race_time: float) -> void:
	if _rec_on and race_time >= _next and is_instance_valid(player):
		var xf := player.global_transform
		var q := xf.basis.get_rotation_quaternion()
		_rec.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])
		_next += 1.0 / HZ
	if _vis == null or _best.is_empty() or not _rec_on:
		if _vis:
			_vis.visible = false
		return
	var t := (race_time - _t0) * HZ
	var n := _best.size() / STRIDE
	var i := int(t)
	if i >= n - 1:
		_vis.visible = false
		return
	var f := t - float(i)
	var a := i * STRIDE
	var b := a + STRIDE
	var pa := Vector3(_best[a], _best[a + 1], _best[a + 2])
	var pb := Vector3(_best[b], _best[b + 1], _best[b + 2])
	var qa := Quaternion(_best[a + 3], _best[a + 4], _best[a + 5], _best[a + 6])
	var qb := Quaternion(_best[b + 3], _best[b + 4], _best[b + 5], _best[b + 6])
	_vis.global_transform = Transform3D(Basis(qa.slerp(qb, f)), pa.lerp(pb, f))
	var spd := pa.distance_to(pb) * HZ
	_vis.set("showroom_spin", float(_vis.get("showroom_spin")) + spd / 0.32 / 60.0)
	# Fade out when the player is right on top of it (no flicker through the body).
	var d := pa.distance_to(player.global_position) if is_instance_valid(player) else 99.0
	_vis.visible = true
	var alpha := clampf((d - 2.0) / 6.0, 0.0, 1.0)
	for n2 in _geo:
		(n2 as GeometryInstance3D).transparency = lerpf(0.92, 0.6, alpha)
