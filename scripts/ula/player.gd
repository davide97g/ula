extends CharacterBody3D
## The player on foot: walk / run / sprint / jump relative to the camera, punch, spray (the
## tag system drives the "spray" state), get in and out of any car (ula_game.gd does the
## swap). Collision layer 4 (people), stands on the world (1) and bumps into cars (2).

const Person := preload("res://scripts/ula/person.gd")

signal punched(target: Node3D)

const WALK := 2.3
const RUN := 5.6
const SPRINT := 7.6
const JUMP := 5.2
const GRAVITY := 18.0

var cam: Camera3D               ## OrbitCamera
var ow: Node3D                  ## OpenWorld
var person: Node3D
var controls := true
var spraying := false
var health := 100.0
var stamina := 1.0

var _punch_t := 0.0
var _foot_t := 0.0
var _air_t := 0.0
var _heading := Vector3.FORWARD


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	cs.shape = cap
	cs.position = Vector3(0, 0.88, 0)
	add_child(cs)
	person = Person.new()
	person.name = "Person"
	person.look = {"sex": "male", "skin": "#b98863", "top": "#151517", "top2": "#ff2a6a", "pants": "#2a2c31",
		"shoes": "#f4f4f2", "hair": "#120d0a", "hairstyle": "Hair_Buzzed", "hat": "cap", "hoodie": true, "height": 1.0}
	add_child(person)


func _physics_process(delta: float) -> void:
	if not visible:
		return
	_punch_t = maxf(_punch_t - delta, 0.0)
	var input := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_fwd"))
	if not controls or spraying:
		input = Vector2.ZERO
	if input.length() > 1.0:
		input = input.normalized()
	var basis_flat: Basis = cam.flat_basis() if cam and cam.has_method("flat_basis") else Basis()
	var dir := basis_flat * Vector3(input.x, 0, input.y)
	var sprinting := Input.is_action_pressed("sprint") and input.length() > 0.3 and stamina > 0.05
	var top := WALK + (RUN - WALK) * clampf(input.length() * 1.4 - 0.4, 0.0, 1.0)
	if sprinting:
		top = SPRINT
		stamina = maxf(stamina - delta * 0.12, 0.0)
	else:
		stamina = minf(stamina + delta * 0.2, 1.0)
	var want := dir * top
	var acc := 22.0 if is_on_floor() else 5.0
	velocity.x = move_toward(velocity.x, want.x, acc * delta)
	velocity.z = move_toward(velocity.z, want.z, acc * delta)
	if is_on_floor():
		_air_t = 0.0
		if controls and not spraying and Input.is_action_just_pressed("jump"):
			velocity.y = JUMP
	else:
		_air_t += delta
		velocity.y -= GRAVITY * delta
	move_and_slide()
	# never fall through an unbuilt / missing ground
	if ow and global_position.y < ow.height(global_position.x, global_position.z) - 2.0:
		global_position.y = ow.height(global_position.x, global_position.z) + 0.2
		velocity.y = 0.0
	var hv := Vector2(velocity.x, velocity.z)
	if hv.length() > 0.4:
		_heading = Vector3(hv.x, 0, hv.y).normalized()
	if spraying:
		pass
	elif cam and cam.get("fp"):
		person.rotation.y = cam.yaw
	elif hv.length() > 0.4:
		var yaw := atan2(-_heading.x, -_heading.z)
		person.rotation.y = lerp_angle(person.rotation.y, yaw, 1.0 - exp(-delta * 12.0))
	person.speed = hv.length()
	person.sprint = sprinting
	if person.state == "down" and not controls:
		pass
	elif _punch_t > 0.0:
		person.set_state("punch")
	elif spraying:
		person.set_state("spray")
	elif _air_t > 0.15:
		person.set_state("air")
	else:
		person.set_state("walk")
	# footsteps
	if is_on_floor() and hv.length() > 1.0:
		_foot_t += delta * hv.length() * 0.42
		if _foot_t > 1.0:
			_foot_t = 0.0
			Sounds.play3d("step_%d" % (randi() % 4), global_position, -14.0 if hv.length() < 4.0 else -8.0)
	if controls and Input.is_action_just_pressed("attack") and _punch_t <= 0.0 and not spraying:
		_punch()


func facing() -> Vector3:
	return -person.global_basis.z


func face(dir: Vector3) -> void:
	dir.y = 0.0
	if dir.length() > 0.01:
		person.rotation.y = atan2(-dir.x, -dir.z)


func _punch() -> void:
	_punch_t = 0.35
	person.action_t = 0.0
	var fwd := facing()
	var best: Node3D = null
	var best_d := 1.6
	for n in get_tree().get_nodes_in_group("peds"):
		var p: Node3D = n
		var d := p.global_position - global_position
		d.y = 0.0
		if d.length() < best_d and d.normalized().dot(fwd) > 0.3:
			best = p
			best_d = d.length()
	Sounds.play3d("punch_%d" % (randi() % 3), global_position + fwd, -6.0 if best else -16.0)
	if best:
		punched.emit(best)


func place(at: Vector3, heading: Vector3) -> void:
	global_position = at
	velocity = Vector3.ZERO
	_heading = heading
	face(heading)
