extends Camera3D
## Third-person camera on foot: over the right shoulder, mouse / right stick orbit, pulls in
## against walls. Captures the mouse while playing.

var target: Node3D
var yaw := 0.0
var pitch := -0.12
var dist := 2.1
var shoulder := 0.42
var height := 1.62
var mode := 0                   ## index in MODES (C cycles on foot)
var fp := false                 ## first person: the body is hidden by player.gd

## On foot: close over the shoulder (default), first person, wide.
const MODES := [
	{"name": "SPALLA", "dist": 2.1, "shoulder": 0.42, "height": 1.62, "fov": 68.0, "fp": false},
	{"name": "PRIMA PERSONA", "dist": 0.0, "shoulder": 0.0, "height": 1.66, "fov": 74.0, "fp": true},
	{"name": "LARGA", "dist": 4.3, "shoulder": 0.55, "height": 1.55, "fov": 70.0, "fp": false},
]
var sens := 0.0032
var shake := 0.0

var _cur := Vector3.ZERO
var _noise := FastNoiseLite.new()
var _t := 0.0


func _ready() -> void:
	near = 0.08
	far = 2400.0
	set_mode(0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func cycle() -> void:
	set_mode((mode + 1) % MODES.size())


func set_mode(m: int) -> void:
	mode = m
	var d: Dictionary = MODES[m]
	dist = d.dist
	shoulder = d.shoulder
	height = d.height
	fov = d.fov
	fp = d.fp


func snap_behind(heading: Vector3) -> void:
	yaw = atan2(-heading.x, -heading.z)
	if target:
		_cur = target.global_position


func _unhandled_input(e: InputEvent) -> void:
	if not current:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= e.relative.x * sens
		pitch = clampf(pitch - e.relative.y * sens, -1.2, 0.55)


## Flat forward / right of the view (for movement).
func flat_basis() -> Basis:
	return Basis(Vector3.UP, yaw)


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	_t += delta
	var lx := Input.get_action_strength("look_right") - Input.get_action_strength("look_left")
	var ly := Input.get_action_strength("look_down") - Input.get_action_strength("look_up")
	yaw -= lx * delta * 2.6
	pitch = clampf(pitch - ly * delta * 1.8, -1.2, 0.55)
	var tp := target.get_global_transform_interpolated().origin if target is PhysicsBody3D else target.global_position
	_cur = _cur.lerp(tp, 1.0 - exp(-delta * 22.0)) if _cur != Vector3.ZERO else tp
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var pivot := _cur + Vector3.UP * height + (Basis(Vector3.UP, yaw) * Vector3(shoulder, 0, 0))
	if fp:   # eyes, a bit forward of the head
		pivot = tp + Vector3.UP * height + Basis(Vector3.UP, yaw) * Vector3(0, 0, -0.12)
		global_position = pivot
		look_at(pivot + b * Vector3(0, 0, -6.0), Vector3.UP)
		return
	var want := pivot + b * Vector3(0, 0, dist)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pivot, want, 1)
	var h := space.intersect_ray(q)
	if not h.is_empty():
		want = (h.position as Vector3) + (pivot - want).normalized() * 0.25
	global_position = want
	look_at(pivot + b * Vector3(0, 0, -6.0), Vector3.UP)
	shake = move_toward(shake, 0.0, delta * 2.5)
	if shake > 0.0:
		rotate_object_local(Vector3.RIGHT, _noise.get_noise_2d(_t * 40.0, 0.0) * shake * 0.05)
		rotate_object_local(Vector3.UP, _noise.get_noise_2d(0.0, _t * 40.0) * shake * 0.05)
