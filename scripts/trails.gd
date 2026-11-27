extends Node3D

const Art = preload("res://scripts/art.gd")
const CAPACITY := 128
var trail_nodes: Array[MeshInstance3D] = []
var lives := PackedFloat32Array()
var max_lives := PackedFloat32Array()
var sizes := PackedVector3Array()
var velocities := PackedVector3Array()
var birth_colors := PackedColorArray()
var cursor := 0
var remainder := 0.0
var rng := RandomNumberGenerator.new()
var drift_mesh := SphereMesh.new()
var strip_mesh := BoxMesh.new()

func _ready() -> void:
	rng.seed = 337242
	drift_mesh.radial_segments = 8
	drift_mesh.rings = 4
	strip_mesh.size = Vector3.ONE
	for i in CAPACITY:
		var n := MeshInstance3D.new()
		n.mesh = strip_mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		n.material_override = mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		n.hide()
		trail_nodes.append(n)
		lives.append(0)
		max_lives.append(1)
		sizes.append(Vector3.ONE)
		velocities.append(Vector3.ZERO)
		birth_colors.append(Color.WHITE)

func clear() -> void:
	for i in CAPACITY:
		trail_nodes[i].hide()
		lives[i] = 0.0

func emit_puff(at: Vector3, direction: Vector3, color: Color, size: Vector3, time: float, movement: Vector3, smoke: bool) -> void:
	var i := cursor
	cursor = (cursor+1)%CAPACITY
	var n := trail_nodes[i]
	n.mesh = drift_mesh if smoke else strip_mesh
	n.position = at
	n.rotation = Vector3.ZERO
	if direction.length_squared() > 0.2:
		n.look_at(at+direction,Vector3.UP)
	n.scale = size
	(n.material_override as StandardMaterial3D).albedo_color = color
	lives[i] = time
	max_lives[i] = time
	sizes[i] = size
	velocities[i] = movement
	birth_colors[i] = color
	n.show()

func during_drive(car, delta: float) -> void:
	remainder += delta
	if remainder < 0.045:
		return
	remainder = fmod(remainder, 0.045)
	var drive_dir: Vector3 = -car.basis.z
	if car.boosting:
		for side in [-1.0,1.0]:
			var out: Vector3 = car.to_global(Vector3(side*0.63,0.26,2.27))
			emit_puff(out-drive_dir*0.37,drive_dir,Color("#80e5ff"),Vector3(0.043,0.045,1.18),0.34,-drive_dir*12.0,false)
			emit_puff(out,drive_dir,Color("#ffe4a0"),Vector3(0.10,0.065,0.78),0.20,-drive_dir*7.0,false)
	elif car.drift_amount > 0.22:
		for side in [-1.0,1.0]:
			var out: Vector3 = car.to_global(Vector3(side*0.76,0.23,1.43))
			var shade := Color(0.63,0.71,0.71,0.24) if side < 0 else Color(0.61,0.52,0.52,0.24)
			emit_puff(out,Vector3.ZERO,shade,Vector3(0.55,0.36,0.72),0.88,Vector3(side*0.58,0.8,0.15),true)
			emit_puff(out-Vector3.UP*0.20,drive_dir,Color(0.038,0.044,0.046,0.89),Vector3(0.132,0.015,maxf(car.speed*0.05,0.45)),1.8,Vector3.ZERO,false)

func burst(at: Vector3, direction: Vector3) -> void:
	for i in 22:
		var velocity := direction*rng.randf_range(0.0,11.0) + Vector3(rng.randf_range(-7,7),rng.randf_range(0.5,5.4),rng.randf_range(-5,5))
		emit_puff(at,direction,Color("#ffb55e"),Vector3(0.058,0.06,rng.randf_range(0.17,0.50)),rng.randf_range(0.20,0.52),velocity,false)

func _process(delta: float) -> void:
	for i in CAPACITY:
		if lives[i] <= 0.0:
			continue
		lives[i] -= delta
		var n := trail_nodes[i]
		if lives[i] <= 0:
			n.hide()
			continue
		n.position += velocities[i]*delta
		var fraction := lives[i]/max_lives[i]
		var c := birth_colors[i]
		c.a *= smoothstep(0.0,0.65,fraction)
		(n.material_override as StandardMaterial3D).albedo_color = c
		if n.mesh == drift_mesh:
			n.scale = sizes[i]*(1.0+(1.0-fraction)*2.45)
