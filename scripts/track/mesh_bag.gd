extends RefCounted
## Collects triangles per material and flushes them as merged MeshInstance3D chunks
## (one draw call per material per chunk). Used by the track builder and dressers.

var tools := {}


func st(mat: Material) -> SurfaceTool:
	if not tools.has(mat):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[mat] = s
	return tools[mat]


## Quad a-b-c-d, counter-clockwise seen from the front; the front (and the normal) is
## n = (b - a) x (d - a). Godot's front faces are CLOCKWISE seen from outside, so the
## triangles are emitted as (a, c, b), (a, d, c).
func quad(mat: Material, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], uv2 := Vector2.ZERO, col := Color.WHITE) -> void:
	var s := st(mat)
	var n := (b - a).cross(d - a).normalized()
	if n.length_squared() < 0.5:
		n = (c - b).cross(a - b).normalized() * -1.0
	for k in [0, 2, 1, 0, 3, 2]:
		s.set_normal(n)
		s.set_uv(uv[k])
		s.set_uv2(uv2)
		s.set_color(col)
		s.add_vertex([a, b, c, d][k])


## Quad whose front is forced to face `face` (vertex order is flipped if needed).
func qf(mat: Material, face: Vector3, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col := Color.WHITE) -> void:
	var n := (b - a).cross(d - a)
	if n.dot(face) < 0.0:
		quad(mat, a, d, c, b, [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)], Vector2.ZERO, col)
	else:
		quad(mat, a, b, c, d, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], Vector2.ZERO, col)


## Quad with explicit UVs (one per corner) whose front is forced to face `face`.
func quad_f(mat: Material, face: Vector3, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Array, uv2 := Vector2.ZERO, col := Color.WHITE) -> void:
	if (b - a).cross(d - a).dot(face) < 0.0:
		quad(mat, a, d, c, b, [uv[0], uv[3], uv[2], uv[1]], uv2, col)
	else:
		quad(mat, a, b, c, d, uv, uv2, col)


## Triangle whose front faces `face`.
func tri_f(mat: Material, face: Vector3, a: Vector3, b: Vector3, c: Vector3, uv: Array, uv2 := Vector2.ZERO, col := Color.WHITE) -> void:
	var s := st(mat)
	var n := (b - a).cross(c - a)
	var order := [0, 2, 1]
	if n.dot(face) < 0.0:
		n = -n
		order = [0, 1, 2]
	n = n.normalized()
	var vs := [a, b, c]
	for k in order:
		s.set_normal(n)
		s.set_uv(uv[k])
		s.set_uv2(uv2)
		s.set_color(col)
		s.add_vertex(vs[k])


func box(mat: Material, xf: Transform3D, size: Vector3, uv_m := false, uv2 := Vector2.ZERO, col := Color.WHITE) -> void:
	var h := size * 0.5
	var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
	var faces := [[4, 5, 6, 7, size.x, size.y], [1, 0, 3, 2, size.x, size.y], [5, 1, 2, 6, size.z, size.y],
		[0, 4, 7, 3, size.z, size.y], [7, 6, 2, 3, size.x, size.z], [0, 1, 5, 4, size.x, size.z]]
	for f in faces:
		var w: float = f[4] if uv_m else 1.0
		var hh: float = f[5] if uv_m else 1.0
		quad(mat, xf * c[f[0]], xf * c[f[1]], xf * c[f[2]], xf * c[f[3]],
			[Vector2(0, 0), Vector2(w, 0), Vector2(w, hh), Vector2(0, hh)], uv2, col)


## Thin vertical panel facing `normal` (both faces if two_sided).
func panel(mat: Material, centre: Vector3, normal: Vector3, w: float, h: float, two_sided := false, col := Color.WHITE) -> void:
	var n := Vector3(normal.x, 0, normal.z).normalized()
	var side := Vector3.UP.cross(n).normalized()   # left->right as seen from the front
	var hw := side * w * 0.5
	var hh := Vector3.UP * h * 0.5
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	quad(mat, centre - hw - hh, centre + hw - hh, centre + hw + hh, centre - hw + hh, uv, Vector2(w, h), col)
	if two_sided:
		quad(mat, centre + hw - hh, centre - hw - hh, centre - hw + hh, centre + hw + hh, uv, Vector2(w, h), col)


## Straight beam (box) between two points.
func beam(mat: Material, a: Vector3, b: Vector3, thick: float, col := Color.WHITE) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.001:
		return
	var z := d / l
	var up := Vector3.UP if absf(z.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized()
	var y := z.cross(x)
	box(mat, Transform3D(Basis(x, y, z), (a + b) * 0.5), Vector3(thick, thick, l), false, Vector2.ZERO, col)


func flush(parent: Node3D, name: String, shadows := true, vis_range := 0.0) -> void:
	for mat in tools:
		var s: SurfaceTool = tools[mat]
		s.index()
		var mi := MeshInstance3D.new()
		mi.name = name
		mi.set_meta("cat", name)
		mi.mesh = s.commit()
		mi.material_override = mat
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_range > 0.0:
			mi.visibility_range_end = vis_range
			mi.visibility_range_end_margin = 30.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		parent.add_child(mi)
	tools.clear()
