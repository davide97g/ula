extends Node
## Scripted smoke test (headless): walk forward, get into the nearest car, drive, get out.
## Prints [test] lines; run: godot --headless --audio-driver Dummy --path . -- --autotest --quit-after 60

var game: Node3D
var _t := 0.0
var _step := 0


func _process(delta: float) -> void:
	_t += delta
	var p: Vector3 = game.player_pos()
	if int(_t) != int(_t - delta):
		var extra := ""
		for k in game.systems:
			var s: Node = game.systems[k]
			if s.has_method("debug_line"):
				extra += " %s{%s}" % [k, s.debug_line()]
		print("[test] t=%.0f pos=(%.0f,%.1f,%.0f) car=%s v=%.1f fps=%d tiles=%d%s" % [_t, p.x, p.y, p.z,
			str(game.car.get_meta("kind")) if game.car else "-", game.car.linear_velocity.length() if game.car else game.player.velocity.length(),
			Engine.get_frames_per_second(), game.ow.world.tiles.size(), extra])
	match _step:
		0:
			Input.action_press("move_fwd")
			if _t > 3.0:
				Input.action_release("move_fwd")
				_step = 1
		1:
			var c: RigidBody3D = game.nearest_car(game.player.global_position, 400.0)
			if c:
				game.player.global_position = c.global_position - c.global_basis.x * 2.0
				game.enter_car(c)
				print("[test] entered ", c.get_meta("kind"))
				_step = 2
			elif _t > 8.0:
				var xf := Transform3D(Basis(), game.player.global_position + Vector3(3, 1, 0))
				game.enter_car(game.spawn_car("rs3", xf))
				_step = 2
		2:
			Input.action_press("accelerate")
			if _t > 20.0:
				Input.action_release("accelerate")
				Input.action_press("brake")
				_step = 3
		3:
			if game.car and game.car.linear_velocity.length() < 2.0:
				Input.action_release("brake")
				game.exit_car()
				print("[test] exited at ", game.player.global_position)
				_step = 4
