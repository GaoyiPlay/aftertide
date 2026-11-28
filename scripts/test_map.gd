extends Node3D

const Art = preload("res://scripts/art.gd")
var platform
var dome: MeshInstance3D

func _ready() -> void:
	_build_ground()
	_build_light()
	_build_markings()
	platform = preload("res://scenes/player_platform.tscn").instantiate()
	platform.vehicle_index = int(get_tree().get_meta("aftertide_vehicle",0))
	platform.position = Vector3(0,0,110)
	add_child(platform)
	platform.exit_requested.connect(_return_to_menu)
	platform.objective_title = "自由测试场"
	platform.objective_secondary = "2 km × 2 km · U 弯 / 定圆 / 360° · 暂停可重置"

func _return_to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")

func _build_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "OpenAsphalt2000m"
	body.collision_layer = 1
	body.collision_mask = 4
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000,1,2000)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -0.5
	body.add_child(collider)
	add_child(body)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(2000,2000)
	plane.mesh = mesh
	var pavement := ShaderMaterial.new()
	pavement.shader = preload("res://assets/pavement.gdshader")
	plane.material_override = pavement
	add_child(plane)
	var surrounding := Art.box(self,Vector3(0,-0.65,0),Vector3(4000,0.2,4000),Art.material(Color("#566663")))
	surrounding.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_light() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("#82919d")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#c4d5e0")
	settings.ambient_light_energy = 0.8
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.fog_enabled = true
	settings.fog_density = 0.0007
	settings.fog_light_color = Color("#849aa6")
	environment.environment = settings
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-31,-145,0)
	sun.light_color = Color("#ffe3c7")
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160
	add_child(sun)
	dome = MeshInstance3D.new()
	var sky := SphereMesh.new()
	sky.radius = 1700
	sky.height = 3400
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/sky-dome.gdshader")
	mat.set_shader_parameter("panorama",preload("res://assets/dusk-panorama.jpg"))
	dome.mesh = sky
	dome.material_override = mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dome)

func _stripe(at: Vector3, length: float, yaw: float, material: Material, width: float = 0.18) -> void:
	var line := Art.box(self,at+Vector3.UP*0.012,Vector3(width,0.015,length),material)
	line.rotation.y = yaw
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _arc(at: Vector3, radius: float, start: float, end: float, material: Material) -> void:
	var steps := maxi(20,ceili(absf(end-start)*radius/3.5))
	for i in steps:
		var a := lerpf(start,end,float(i)/steps)
		var b := lerpf(start,end,float(i+1)/steps)
		var p := at+Vector3(cos(a),0,sin(a))*radius
		var q := at+Vector3(cos(b),0,sin(b))*radius
		_stripe((p+q)*0.5,p.distance_to(q)+0.05,atan2(q.x-p.x,q.z-p.z),material)

func _sign(text: String, at: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = preload("res://assets/ui-cjk.otf")
	label.font_size = 56
	label.pixel_size = 0.028
	label.modulate = Color("#d4f8ee")
	label.outline_modulate = Color("#15272c")
	label.position = at+Vector3.UP*3.0
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)

func _build_markings() -> void:
	var white := Art.material(Color("#c9d4cc"),0.9)
	var teal := Art.material(Color("#77c9bd"),0.9)
	var yellow := Art.material(Color("#dfb767"),0.9)
	# Central pad stays open. All training layouts are paint, not invisible walls.
	for x in [-7.0,7.0]:
		_stripe(Vector3(x,0,-300),1500.0,0.0,white)
	for z in range(-950,451,25):
		_stripe(Vector3(0,0,z),10.0,0.0,yellow)
	_sign("高速制动直线 / 1500 m",Vector3(0,0,145))
	for radius in [18.0,35.0,65.0]:
		_arc(Vector3(-230,0,-110),radius,0,TAU,teal)
	_sign("定圆 / DONUT / 360°",Vector3(-230,0,-26))
	for radius in [42.0,56.0]:
		_arc(Vector3(240,0,-150),radius,PI,TAU,white)
		for x in [-radius,radius]:
			_stripe(Vector3(240+x,0,-35),230.0,0.0,white)
	_sign("U 型弯 / 180°",Vector3(240,0,103))
	for x in [205.0,219.0]:
		_stripe(Vector3(x,0,-500),190.0,0.0,teal)
	for z in [-588.0,-602.0]:
		_stripe(Vector3(310,0,z),210.0,PI*0.5,teal)
	_sign("直角弯 / 90°",Vector3(240,0,-403))
	_sign("自由空地区 / FREE SLIDE",Vector3(-330,0,-540))
	for x in [-990.0,990.0]:
		_stripe(Vector3(x,0,0),1980.0,0.0,yellow,0.5)
	for z in [-990.0,990.0]:
		_stripe(Vector3(0,0,z),1980.0,PI*0.5,yellow,0.5)
	# Peripheral hangar provides a readable horizon and an orientation landmark.
	Art.box(self,Vector3(680,10,650),Vector3(120,20,65),Art.material(Color("#526875")))
	_sign("AFTERTIDE / VEHICLE LAB",Vector3(680,0,600))

func _process(_delta: float) -> void:
	if is_instance_valid(platform):
		dome.global_position = platform.camera.global_position
