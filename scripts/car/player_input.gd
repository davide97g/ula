extends Node
## Keyboard + gamepad -> car inputs. Analog where possible; keyboard steering is shaped by
## car.gd's input smoothing. Actions are registered in code (scripts/core/game.gd).

var car: RigidBody3D
var enabled := true


func _physics_process(_d: float) -> void:
	if car == null or not enabled:
		return
	var thr := Input.get_action_strength("accelerate")
	var brk := Input.get_action_strength("brake")
	var st := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	car.throttle = thr
	car.brake = brk
	car.steer = clampf(st, -1.0, 1.0)
	car.handbrake = Input.is_action_pressed("handbrake")
	car.nitro = Input.is_action_pressed("nitro")
	if Input.is_action_just_pressed("shift_up"):
		car.shift_up = true
	if Input.is_action_just_pressed("shift_down"):
		car.shift_down = true
