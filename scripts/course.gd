extends Node3D

const Art = preload("res://scripts/art.gd")
const Ride = preload("res://scripts/template_ride.gd")
const WIDTH := 7.0
const GUARDRAIL_EDGE := 7.22
const WAYPOINTS := [
	Vector3(0,0,105), Vector3(0,0,-60), Vector3(0,0,-178),
	Vector3(46,0.5,-268), Vector3(164,1.4,-305), Vector3(230,2.2,-389),
	Vector3(238,3,-535), Vector3(245,4,-765), Vector3(287,9,-972),
	Vector3(395,18,-1114), Vector3(516,36,-1200), Vector3(557,52,-1311),
	Vector3(494,65,-1413), Vector3(361,72,-1454), Vector3(319,71,-1552),
	Vector3(394,60,-1678), Vector3(526,44,-1739), Vector3(678,29,-1782),
	Vector3(786,15,-1909), Vector3(911,6,-1966), Vector3(1068,4,-1936),
	Vector3(1238,4,-1885), Vector3(1410,4,-1875), Vector3(1545,4,-1909),
	Vector3(1688,4,-1948), Vector3(1810,4,-1954), Vector3(1890,4,-1954)
]
const ZONES := ["旧城 · 工业环线", "海线高速", "北脊山路", "港湾引道", "湾汐市 · 第七码头"]
var curve := Curve3D.new()
var total := 0.0
var marks: Array[float] = []
var gate_nodes: Array[Node3D] = []
var gate_materials: Array[StandardMaterial3D] = []
var rng := RandomNumberGenerator.new()
var rng_roads := RandomNumberGenerator.new()
var asphalt: ShaderMaterial
var concrete: StandardMaterial3D
var charcoal: StandardMaterial3D
var metal: StandardMaterial3D
var amber: StandardMaterial3D
var ice: StandardMaterial3D
var glow: StandardMaterial3D
var panes: StandardMaterial3D
var foliage: StandardMaterial3D

func build() -> void:
	rng.seed = 9853303
	rng_roads.seed = 22309
	curve.bake_interval = 1.15
	for i in WAYPOINTS.size():
		var prev: Vector3 = WAYPOINTS[maxi(0, i - 1)]
		var following: Vector3 = WAYPOINTS[mini(WAYPOINTS.size() - 1, i + 1)]
		var tangent := (following - prev) * 0.162
		curve.add_point(WAYPOINTS[i], -tangent, tangent)
	total = curve.get_baked_length()
	for point in WAYPOINTS:
		marks.append(curve.get_closest_offset(point))
	asphalt = ShaderMaterial.new()
	asphalt.shader = preload("res://assets/pavement.gdshader")
	concrete = Art.material(Color("#55575a"))
	charcoal = Art.material(Color("#292f35"))
	metal = Art.material(Color("#7a8d94"), 0.39, 0.55)
	amber = Art.material(Color("#efb064"), 0.7, 0.0, 0.12)
	ice = Art.material(Color("#b2c3c2"), 0.59)
	glow = Art.material(Color("#ffe5ba"), 0.42, 0.0, 1.7)
	panes = Art.material(Color("#577380"), 0.22, 0.56, 0.09)
	foliage = Art.material(Color("#33474b"))
	_setup_light()
	_build_civil()
	_build_road()
	_build_props()
	_build_port()

func zone(distance: float) -> String:
	if distance < marks[5]:
		return ZONES[0]
	if distance < marks[9]:
		return ZONES[1]
	if distance < marks[18]:
		return ZONES[2]
	if distance < marks[22]:
		return ZONES[3]
	return ZONES[4]

func center(at: float) -> Vector3:
	return curve.sample_baked(clampf(at, 0.0, total), true)

func forward(at: float) -> Vector3:
	return (center(at + 1.7) - center(at - 1.7)).normalized()

func right(at: float) -> Vector3:
	return forward(at).cross(Vector3.UP).normalized()

func point(at: float, offset: float = 0.0, height: float = 0.0) -> Vector3:
	return center(at) + right(at) * offset + Vector3.UP * height

func heading(at: float) -> float:
	var d := forward(at)
	return atan2(-d.x, -d.z)

func turn_rate(at: float) -> float:
	return angle_difference(heading(at - 10.0), heading(at + 10.0)) / 20.0

func _setup_light() -> void:
	var world := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("#677786")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#b8c5d9")
	settings.ambient_light_energy = 0.64
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.fog_enabled = true
	settings.fog_light_color = Color("#7e8794")
	settings.fog_sun_scatter = 0.29
	settings.fog_density = 0.0014
	settings.fog_aerial_perspective = 0.0
	world.environment = settings
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-21, -145, 0)
	sun.light_color = Color("#ffd6af")
	sun.light_energy = 1.07
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120
	add_child(sun)

func _surface(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, mat: Material, title: String) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var view := MeshInstance3D.new()
	view.name = title
	view.mesh = mesh
	view.material_override = mat
	add_child(view)

func _collision_surface(faces: PackedVector3Array, layer: int, title: String) -> void:
	var surface := ConcavePolygonShape3D.new()
	surface.backface_collision = true
	surface.set_faces(faces)
	var parent := StaticBody3D.new()
	parent.name = title
	parent.collision_layer = layer
	parent.collision_mask = Ride.CAR_MASK if layer == Ride.ROAD_MASK else 0
	var collider := CollisionShape3D.new()
	collider.shape = surface
	parent.add_child(collider)
	add_child(parent)

func _quad(vertices: PackedVector3Array, normals: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var n := (b - a).cross(d - a).normalized()
	vertices.append_array(PackedVector3Array([a,d,c,a,c,b]))
	normals.append_array(PackedVector3Array([n,n,n,n,n,n]))

func _ribbon(vertices: PackedVector3Array, normals: PackedVector3Array, lo: float, hi: float, left: float, right_edge: float, height: float) -> void:
	_quad(vertices, normals, point(lo, left, height), point(lo, right_edge, height),
		point(hi, right_edge, height), point(hi, left, height))

func _ground(at: float, side: float) -> Vector3:
	var p := point(at, side)
	var inner := absf(side)
	p.y -= 0.22
	if at > marks[7] and at < marks[19]:
		var spread := smoothstep(marks[7], marks[10], at) * (1.0 - smoothstep(marks[17], marks[19], at))
		var ridge := sin(at * 0.011 + side * 0.019) * 0.48 + sin(at * 0.0031 + side * 0.071) * 0.22
		var uphill := 1.0 if side < 0.0 else -0.28
		p.y += smoothstep(8, 96, inner) * spread * (42 * uphill + 53 * ridge)
		p.y -= smoothstep(75, 450, inner) * 55.0
	elif at > marks[19] and side > 7.4:
		p.y = lerpf(p.y, -2.0, smoothstep(8.0, 31.0, inner))
	else:
		p.y += smoothstep(10, 90, inner) * (sin(at * 0.006 + side * 0.013) * 7.0 + 3.0)
	return p

func _build_road() -> void:
	var terrain := ShaderMaterial.new()
	terrain.shader = preload("res://assets/terrain.gdshader")
	var guard := Art.material(Color("#899095"), 0.39, 0.48)
	guard.cull_mode = BaseMaterial3D.CULL_DISABLED
	for chunk in range(ceili(total / 144.0)):
		var start := chunk * 144.0
		var end := minf(start + 144.0, total)
		var road := PackedVector3Array()
		var road_n := PackedVector3Array()
		var white := PackedVector3Array()
		var white_n := PackedVector3Array()
		var golden := PackedVector3Array()
		var golden_n := PackedVector3Array()
		var ground := PackedVector3Array()
		var ground_n := PackedVector3Array()
		var colors := PackedColorArray()
		var rails := PackedVector3Array()
		var rails_n := PackedVector3Array()
		var walls := PackedVector3Array()
		var wall_n := PackedVector3Array()
		var shoulders := PackedVector3Array()
		var shoulder_n := PackedVector3Array()
		for index in range(ceili((end - start) / 3.0)):
			var lo := start + index * 3.0
			var hi := minf(lo + 3.0, end)
			_ribbon(road, road_n, lo, hi, -WIDTH, WIDTH, 0)
			for side in [-1.0, 1.0]:
				var outer_start := _ground(lo,side*13.0)
				var outer_end := _ground(hi,side*13.0)
				_quad(shoulders,shoulder_n,point(lo,side*WIDTH),outer_start,outer_end,point(hi,side*WIDTH))
				var runoff_start := point(lo,side*18.0)
				var runoff_end := point(hi,side*18.0)
				runoff_start.y = outer_start.y - 0.08
				runoff_end.y = outer_end.y - 0.08
				_quad(shoulders,shoulder_n,outer_start,runoff_start,runoff_end,outer_end)
				_ribbon(white, white_n, lo, hi, side * 6.32 - 0.075, side * 6.32 + 0.075, 0.013)
				if index % 4 < 2:
					_ribbon(white, white_n, lo, hi, side * 3.3 - 0.044, side * 3.3 + 0.044, 0.013)
				_ribbon(golden, golden_n, lo, hi, side * 0.16 - 0.043, side * 0.16 + 0.043, 0.015)
				if lo > marks[4] and lo < marks[21]:
					_quad(walls,wall_n,point(lo,side*GUARDRAIL_EDGE,-0.08),point(hi,side*GUARDRAIL_EDGE,-0.08),
						point(hi,side*GUARDRAIL_EDGE,1.13),point(lo,side*GUARDRAIL_EDGE,1.13))
					_quad(rails, rails_n, point(lo, side * GUARDRAIL_EDGE, 0.51), point(hi, side * GUARDRAIL_EDGE, 0.51),
						point(hi, side * GUARDRAIL_EDGE, 0.77), point(lo, side * GUARDRAIL_EDGE, 0.77))
					if index % 3 == 0:
						_quad(rails, rails_n, point(lo, side * 7.27, -0.05), point(lo + 0.11, side * 7.27, -0.05),
							point(lo + 0.11, side * 7.27, 0.81), point(lo, side * 7.27, 0.81))
			if index % 3 != 0:
				continue
			var next := minf(lo + 9.0, end)
			var lateral := [-500.0,-300.0,-160.0,-95.0,-61.0,-38.0,-23.0,-13.0,-6.96,6.96,13.0,23.0,38.0,61.0,95.0,160.0,300.0,500.0]
			for i in range(lateral.size() - 1):
				if i == 8:
					continue
				var a: float = lateral[i]
				var b: float = lateral[i + 1]
				var shade := Color("#4a4c4f") if minf(absf(a), absf(b)) < 7.0 else Color("#464d40")
				shade = shade.darkened(rng_roads.randf_range(-0.09,0.12))
				_quad(ground, ground_n, _ground(lo,a), _ground(lo,b), _ground(next,b), _ground(next,a))
				for j in 6:
					colors.append(shade)
		_surface(road, road_n, PackedColorArray(), asphalt, "Pavement")
		var lane_faces := road.duplicate()
		lane_faces.append_array(shoulders)
		_collision_surface(lane_faces,Ride.ROAD_MASK,"RoadCollision")
		_surface(white, white_n, PackedColorArray(), ice, "Lines")
		_surface(golden, golden_n, PackedColorArray(), amber, "Median")
		_surface(ground, ground_n, colors, terrain, "Terrain")
		if not rails.is_empty():
			_surface(rails, rails_n, PackedColorArray(), guard, "Guardrails")
			_collision_surface(walls,Ride.BARRIER_MASK,"GuardrailCollision")

func _build_civil() -> void:
	var city_scene: PackedScene = preload("res://assets/city.glb")
	var city := city_scene.instantiate() as Node3D
	add_child(city)
	city.name = "CityWest"
	city.position = Vector3(-58, -0.25, -70)
	city.scale = Vector3.ONE * 2.6
	var east := city_scene.instantiate() as Node3D
	add_child(east)
	east.name = "CityEast"
	east.position = Vector3(61, -0.45, -18)
	east.scale = Vector3.ONE * 2.9
	east.rotation.y = PI
	for x in [-10.5,10.5]:
		Art.box(self, Vector3(x,-0.07,-88), Vector3(6.4,0.42,389), concrete)

func _trees(source: PackedScene, positions: Array[Transform3D]) -> void:
	var visual := source.instantiate() as Node3D
	var sectors: Dictionary = {}
	for tree in positions:
		var key := Vector2i(floori(tree.origin.x/160.0),floori(tree.origin.z/160.0))
		if not sectors.has(key):
			sectors[key] = []
		sectors[key].append(tree)
	for child in visual.find_children("*", "MeshInstance3D", true, false):
		for group in sectors.values():
			var origin: Vector3 = group[0].origin
			var meshes := MultiMesh.new()
			meshes.transform_format = MultiMesh.TRANSFORM_3D
			meshes.mesh = (child as MeshInstance3D).mesh
			meshes.instance_count = group.size()
			for i in group.size():
				var tree: Transform3D = group[i]
				tree.origin -= origin
				meshes.set_instance_transform(i,tree)
			var forest := MultiMeshInstance3D.new()
			forest.multimesh = meshes
			forest.visibility_range_end = 470.0
			forest.visibility_range_end_margin = 32.0
			forest.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			forest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(forest)
			forest.position = origin
	visual.free()

func _build_props() -> void:
	var pines: Array[Transform3D] = []
	var oaks: Array[Transform3D] = []
	for offset in range(64, int(marks[19]), 37):
		for flank in [-1,1]:
			for i in 3:
				var at := float(offset) + rng.randf_range(-13,13)
				var side: float = flank * rng.randf_range(11.5,61.0)
				if offset < marks[4] and absf(side) > 15.0:
					continue
				var is_pine := offset > marks[7] and rng.randf() > 0.29
				var k := rng.randf_range(0.016,0.043) if is_pine else rng.randf_range(1.8,4.9)
				var tree := Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*k),_ground(at,side))
				if is_pine:
					pines.append(tree)
				else:
					oaks.append(tree)
		if offset % 3 == 0 or offset < marks[4]:
			_lamp(float(offset), 8.1)
	_trees(preload("res://assets/pine.glb"),pines)
	_trees(preload("res://assets/oak.glb"),oaks)
	for index in range(10,17):
		var at := marks[index]
		for d in [-12.0, 2.0, 16.0]:
			var side := -8.5 if turn_rate(at) < 0.0 else 8.5
			var signpost := Node3D.new()
			add_child(signpost)
			signpost.position = point(at+d,side)
			signpost.rotation.y = heading(at+d)
			Art.box(signpost, Vector3(0,0.83,0), Vector3(0.11,1.7,0.11), metal)
			Art.box(signpost, Vector3(0,1.72,0), Vector3(0.99,0.59,0.11), charcoal)
			var symbol := "‹" if side > 0.0 else "›"
			Art.branch(signpost,symbol,Vector3(0,1.73,0.063),Color("#ffd689"),0.016,0.0)
	for z in [337.0, 655.0, 950.0]:
		_sign(z, "海线高速" if z < 400 else "北脊山路", "COAST 04" if z < 400 else "NORTH RIDGE")

func _lamp(at: float, side: float) -> void:
	var arm := Node3D.new()
	add_child(arm)
	arm.position = point(at,side)
	arm.rotation.y = heading(at)
	var direction := signf(side)
	Art.box(arm, Vector3(0,3.8,0), Vector3(0.11,7.6,0.11), metal)
	Art.beam(arm, Vector3(0,7.2,0), Vector3(-direction*2.1,7.9,0), 0.09,0.09,metal)
	Art.box(arm, Vector3(-direction*2.23,7.88,0), Vector3(0.45,0.10,0.27), glow)

func _sign(at: float, title: String, latin: String) -> void:
	var frame := Node3D.new()
	add_child(frame)
	frame.position = point(at, 0)
	frame.rotation.y = heading(at)
	Art.box(frame,Vector3(-7.9,3.4,0),Vector3(0.3,6.8,0.3),metal)
	Art.box(frame,Vector3(7.9,3.4,0),Vector3(0.3,6.8,0.3),metal)
	Art.box(frame,Vector3(0,6.74,0),Vector3(16.2,0.25,0.25),metal)
	Art.box(frame,Vector3(2.9,6.48,0.16),Vector3(5.4,1.43,0.16),Art.material(Color("#244b58")))
	Art.branch(frame,title,Vector3(2.9,6.63,0.27),Color("#ebf2ed"),0.013,0)
	Art.branch(frame,latin,Vector3(2.9,6.14,0.27),Color("#a2cbd0"),0.006,0)

func _build_port() -> void:
	var water := ShaderMaterial.new()
	water.shader = preload("res://assets/water.gdshader")
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1770,1020)
	sea.mesh = plane
	sea.material_override = water
	add_child(sea)
	sea.position = Vector3(1250,0.05,-2364)
	var port := Node3D.new()
	add_child(port)
	port.position = point(marks[23],-11.0)
	port.rotation.y = heading(marks[23])
	var hull := Art.material(Color("#844e43"), 0.56, 0.19)
	var container_colors := [hull,Art.material(Color("#385960")),Art.material(Color("#606963")),Art.material(Color("#aa7348"))]
	for row in 3:
		for i in 12:
			var height := rng.randi_range(1,3)
			var at := Vector3(-24.0-row*8.2,1.42,-71.0+i*10.8)
			for h in height:
				Art.box(port,at+Vector3.UP*h*2.8,Vector3(5.7,2.73,9.85),container_colors[(i+h+row)%4])
	for i in 5:
		var z := -89.0 + i * 33.0
		Art.beam(port,Vector3(-61,0,z),Vector3(-61,27,z),1.0,1.05,hull)
		Art.beam(port,Vector3(-55,0,z+6),Vector3(-61,21,z),0.7,0.8,hull)
		Art.beam(port,Vector3(-62,27,z),Vector3(-26,30,z),0.9,1.0,hull)
		Art.beam(port,Vector3(-37,29,z),Vector3(-37,13,z),0.12,0.12,metal)
		Art.box(port,Vector3(-37,12.9,z),Vector3(2.3,0.28,0.6),glow)
	for i in 26:
		var at := marks[21] + i * 20
		var height := rng.randf_range(14,96)
		var width := rng.randf_range(12,34)
		var building := point(at, rng.randf_range(-240,-95))
		building.y = height * 0.45
		Art.box(self,building,Vector3(width,height,width*0.68),panes if i % 3 == 0 else charcoal)
		for j in range(1,int(height/8)):
			Art.box(self,building+Vector3(0,-height*0.5+j*8,width*0.34+0.04),Vector3(width*0.81,0.75,0.10),glow if j%3 == 0 else metal)
	for i in 12:
		_lamp(marks[19]+i*57.0,-8.7)
	_sign(marks[22]+32.0,"湾汐市  ·  第七码头","BAYWATER / PIER 07")

func gate(at: float, title: String) -> void:
	var frame := Node3D.new()
	add_child(frame)
	frame.position = point(at)
	frame.rotation.y = heading(at)
	var signal_mat := Art.material(Color("#f98065"),0.34,0.15,1.35)
	for side in [-1,1]:
		var x: float = side * 6.45
		var h := 3.62 if side == 1 else 2.44
		Art.box(frame,Vector3(x,0.14,0),Vector3(0.96,0.28,0.83),charcoal)
		Art.box(frame,Vector3(x,h*0.50,0),Vector3(0.25,h,0.43),charcoal)
		Art.beam(frame,Vector3(x,0.48,0.23), Vector3(x,h,0.23),0.105,0.055,signal_mat)
		Art.beam(frame,Vector3(x,h,0.23), Vector3(x-side*0.79,h+0.34,0.23),0.12,0.055,signal_mat)
	var plate := Art.box(frame,Vector3(6.05,3.30,0.46),Vector3(1.57,0.43,0.072),charcoal)
	plate.rotation.z = 0.14
	Art.branch(frame,title,Vector3(6.02,3.32,0.507),Color("#ffdbbf"),0.0054,0.0)
	for i in 14:
		Art.box(frame,Vector3(-6.12+i*0.94,0.027,0),Vector3(0.56,0.022,0.13),signal_mat)
	gate_nodes.append(frame)
	gate_materials.append(signal_mat)
	frame.hide()

func show_gate(index: int) -> void:
	for i in gate_nodes.size():
		gate_nodes[i].visible = i == index

func pulse_gate(index: int, time: float) -> void:
	if index >= 0 and index < gate_materials.size():
		gate_materials[index].emission_energy_multiplier = 1.30 + sin(time*4.2)*0.44
