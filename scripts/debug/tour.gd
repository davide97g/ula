extends Node
## Camera tour for screenshots (web build + build/shot/shot.mjs): each pose places the player
## (or a car), waits for the streaming, prints "[pose] name". ?play&tour=1[&hour=H]

var game: Node3D
var poses := [
	# name, player x, z, camera yaw (rad), pitch
	["piazza", 6.0, 14.0, 0.0, -0.15],
	["piazza_back", 6.0, 14.0, PI, -0.1],
	["battaglia", -60.0, 120.0, 0.8, -0.12],
	["high", 6.0, 14.0, 0.6, -0.75],
]
var _i := 0
var _t := 0.0


func _ready() -> void:
	var extra: String = str(game._args.get("poses", ""))
	if extra != "":
		poses = []
		for p in extra.split(";"):
			var f := p.split(",")
			poses.append([f[0], float(f[1]), float(f[2]), float(f[3]), float(f[4])])
	_go()


func _go() -> void:
	var p: Array = poses[_i]
	var y: float = game.ow.height(p[1], p[2])
	game.player.place(Vector3(p[1], y + 0.2, p[2]), Vector3(0, 0, -1))
	game.foot_cam.yaw = p[3]
	game.foot_cam.pitch = p[4]
	if str(p[0]).begins_with("car"):
		if game.car:
			var old: RigidBody3D = game.car
			game.exit_car()
			old.queue_free()
		var fwd := Vector3(-sin(p[3]), 0, -cos(p[3]))
		var c: RigidBody3D = game.spawn_car("huracan", Transform3D(Basis.looking_at(fwd, Vector3.UP), Vector3(p[1], y + 0.6, p[2])))
		game.enter_car(c)
		game.car.linear_velocity = fwd * 14.0
	_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	if _i >= poses.size():
		return
	if int(_t) != int(_t - delta):
		print("[tour] t=%.0f busy=%s q=%d" % [_t, game.ow.world.is_busy(), game.ow._queue.size()])
	if _t > 10.0 and not game.ow.world.is_busy():
		print("[pose] ", poses[_i][0])
		_i += 1
		if _i >= poses.size():
			print("[tour] done")
		else:
			_t = -6.0
			_go()
