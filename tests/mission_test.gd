extends Node
## Plays mission m1 and m4 by teleporting (headless): godot --headless --audio-driver Dummy --path . -- --play --fresh --mtest --quit-after 90

var game: Node3D
var _t := 0.0
var _phase := 0


func _process(delta: float) -> void:
	_t += delta
	var ms: Node = game.sys("missions")
	if int(_t) != int(_t - delta):
		print("[mtest] t=%.0f %s money=%d resp=%d heat=%d" % [_t, ms.debug_line(), game.money, game.respect, game.sys("police").level])
	match _phase:
		0:
			if _t > 2.0:
				ms._begin(ms.MISSIONS[0])
				_phase = 1
		1:
			ms._talk_q.clear()
			if ms.step >= 0 and str(ms.current.steps[ms.step].t) == "car":
				var c: RigidBody3D = game.spawn_car("hatch", Transform3D(Basis(), game.player.global_position + Vector3(2, 1, 0)))
				game.enter_car(c)
			elif ms.step >= 0 and str(ms.current.steps[ms.step].t) == "goto":
				var tp: Vector3 = ms._marker.global_position + Vector3(0, 1.0, 0)
				game.car.reset_to(Transform3D(Basis(), tp)) if game.car else game.player.place(tp, Vector3.FORWARD)
			if ms.current.is_empty():
				print("[mtest] m1 done: ", game.missions_done)
				game.exit_car()
				_phase = 2
		2:
			ms._begin(ms.MISSIONS[3])
			_phase = 3
		3:
			ms._talk_q.clear()
			if ms.step >= 0 and str(ms.current.steps[ms.step].t) == "pickups":
				for p in ms._st.pickups:
					if is_instance_valid(p):
						game.player.place(p.global_position, Vector3.FORWARD)
						break
			elif ms.step >= 0 and str(ms.current.steps[ms.step].t) == "goto":
				game.player.place(ms._marker.global_position, Vector3.FORWARD)
			if ms.current.is_empty():
				print("[mtest] m4 done: ", game.missions_done)
				_phase = 4
