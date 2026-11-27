extends RefCounted

static func material(color: Color, roughness: float = 0.68, metal: float = 0.0, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metal
	if glow > 0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	return m

static func box(parent: Node3D, at: Vector3, dimensions: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	n.mesh = mesh
	n.material_override = mat
	parent.add_child(n)
	n.position = at
	return n

static func beam(parent: Node3D, a: Vector3, b: Vector3, width: float, depth: float, mat: Material) -> MeshInstance3D:
	var d := b - a
	var n := box(parent, (a + b) * 0.5, Vector3(width, d.length(), depth), mat)
	n.basis = Basis(Quaternion(Vector3.UP, d.normalized()))
	return n

static func branch(parent: Node3D, label_text: String, at: Vector3, color: Color, scale_value: float, facing: float = PI) -> Label3D:
	var l := Label3D.new()
	l.text = label_text
	l.font = load("res://assets/ui-cjk.otf")
	l.font_size = 60
	l.outline_size = 8
	l.modulate = color
	l.pixel_size = scale_value
	l.double_sided = false
	parent.add_child(l)
	l.position = at
	l.rotation.y = facing
	return l
