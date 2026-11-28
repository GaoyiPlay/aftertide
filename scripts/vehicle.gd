extends Node3D

const Art = preload("res://scripts/art.gd")
const Ride = preload("res://scripts/template_ride.gd")
const RIDE_SCENE = preload("res://scenes/template_ride.tscn")
# Each profile contains the model, display text, mass/acceleration/grip, and speed limit.
const DATA := [
	["Skyline GT-R R34", "skyline", "四驱 · 稳定入门", Vector3(1560.0,6.25,1.00), 56.0],
	["Mustang GTD", "mustang", "后驱 · 大扭矩", Vector3(1870.0,6.70,0.94), 61.0],
	["BMW M4 ADRO", "m4", "后驱 · 渐进漂移", Vector3(1710.0,6.45,0.97), 59.0],
	["911 GT3 Touring", "gt3", "后驱 · 高抓地", Vector3(1450.0,6.60,1.08), 59.0],
	["McLaren 765LT", "765lt", "后驱 · 直线加速", Vector3(1380.0,7.20,1.02), 65.0]
]
var slot := 0
var distance := 0.0
var offset := 0.0
var speed := 0.0
var nitro := 0.84
var steering := 0.0
var slip := 0.0
var angle := 0.0
var drift_amount := 0.0
var boosting := false
var braking := false
var barrier_hit := 0.0
var engine_limit := 100.0
var body: Node3D
var trim: Node3D
var wheels: Array[Node3D] = []
var wheel_origins: Array[Vector3] = []
var rear_lights: Array[StandardMaterial3D] = []
var headlight: SpotLight3D
var wheel_roll := 0.0
var beacon: Array[MeshInstance3D] = []
var shadow_plane: MeshInstance3D
var ride_height := 0.046
var rig: Ride
var driving := false
var off_course := false
var recovery_time := 0.0
var reversing := false
var drift_active := false
var drift_angle := 0.0

func configure(vehicle_index: int, detailed: bool = false) -> void:
	slot = vehicle_index
	var model: String = "patrol" if slot == 5 else DATA[slot][1]
	var packed: PackedScene = load("res://assets/%s.glb" % model)
	body = packed.instantiate() as Node3D
	trim = Node3D.new()
	add_child(trim)
	trim.add_child(body)
	body.scale = Vector3.ONE * 100.0
	body.rotation.y = PI
	body.position.y = ride_height
	for n in body.find_children("Wheel*", "Node3D", true, false):
		wheels.append(n)
		wheel_origins.append(n.position)
	if detailed:
		for node in body.find_children("*","MeshInstance3D",true,false):
			var instance := node as MeshInstance3D
			for i in instance.mesh.get_surface_count():
				var source := instance.mesh.surface_get_material(i) as StandardMaterial3D
				if source and ("red_glass" in source.resource_name.to_lower() or "redglass" in source.resource_name.to_lower()):
					var instance_material := source.duplicate() as StandardMaterial3D
					instance_material.emission_enabled = true
					instance_material.emission = Color("#fa4026")
					instance_material.emission_energy_multiplier = 0.21
					rear_lights.append(instance_material)
					instance.set_surface_override_material(i,instance_material)
		headlight = SpotLight3D.new()
		trim.add_child(headlight)
		headlight.position = Vector3(0,0.68,-1.89)
		headlight.rotation.x = -0.14
		headlight.light_color = Color("#f7e6cd")
		headlight.light_energy = 0.68
		headlight.spot_range = 33.0
		headlight.spot_angle = 28.0
		headlight.spot_attenuation = 0.56
		headlight.shadow_enabled = false
	var glass_shadow := ShaderMaterial.new()
	glass_shadow.shader = preload("res://assets/contact.gdshader")
	shadow_plane = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.55,6.6)
	shadow_plane.mesh = plane
	shadow_plane.material_override = glass_shadow
	shadow_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow_plane)
	shadow_plane.position.y = 0.034
	if slot == 5:
		for i in 2:
			var c := Color("#61c7ff") if i == 0 else Color("#ff745b")
			var light := Art.box(trim,Vector3(-0.32+i*0.64,1.16,-0.01),Vector3(0.45,0.104,0.23),Art.material(c,0.3,0.0,3.6))
			beacon.append(light)

func reset(at: float, lateral: float = 0.0, initial_speed: float = 0.0) -> void:
	end_driving()
	if is_instance_valid(rig):
		rig.queue_free()
		rig = null
	reversing = false
	drift_active = false
	off_course = false
	recovery_time = 0.0
	distance = at
	offset = lateral
	speed = initial_speed
	steering = 0
	slip = 0
	angle = 0
	drift_amount = 0
	boosting = false
	braking = false
	barrier_hit = 0

func _start_driving(course) -> void:
	if rig == null:
		rig = RIDE_SCENE.instantiate() as Ride
		rig.top_level = true
		var hubs: Array[Vector3] = []
		for hub in wheel_origins:
			hubs.append(hub * 100.0)
		rig.configure(DATA[slot][3],slot == 0,hubs)
		add_child(rig)
	var direction: Vector3 = course.forward(distance)
	var spawn := Transform3D(Basis.looking_at(direction,Vector3.UP,true),course.point(distance,offset,Ride.SPAWN_CLEARANCE))
	rig.start_at(spawn,direction*speed,nitro)
	trim.rotation = Vector3.ZERO
	driving = true

func end_driving() -> void:
	if driving:
		rig.deactivate()
		driving = false

func hold_driving(held: bool) -> void:
	if driving:
		rig.set_held(held)

func receive_impact(course, from_side: float, strong: bool) -> void:
	if driving:
		rig.receive_impact(course.right(distance),from_side,strong)

func drive(course, gas: float, brake: float, input_turn: float, handbrake: bool, wants_nitro: bool, delta: float) -> void:
	if not driving:
		_start_driving(course)
	var chassis := rig.global_transform
	distance = course.curve.get_closest_offset(chassis.origin)
	var track_center: Vector3 = course.center(distance)
	var side: Vector3 = course.right(distance)
	offset = (chassis.origin-track_center).dot(side)
	var velocity := rig.linear_velocity
	speed = Vector2(velocity.x,velocity.z).length()
	var lim := minf(float(DATA[slot][4]),engine_limit)
	rig.simulate(gas,brake,input_turn,handbrake,wants_nitro,lim,absf(offset)>course.WIDTH,delta)
	if absf(offset) > 3.3 and distance > course.marks[4] and distance < course.marks[21] and chassis.origin.y-track_center.y < 1.08:
		var tangent: Vector3 = course.forward(distance)
		rig.resolve_rail(side*signf(offset),absf(offset),course.GUARDRAIL_EDGE,velocity.dot(tangent)*tangent.y,delta)
	var nose := chassis.basis.z
	angle = angle_difference(course.heading(distance),atan2(-nose.x,-nose.z))
	var overturned := chassis.basis.y.dot(Vector3.UP) < 0.42
	recovery_time = recovery_time + delta if overturned else 0.0
	off_course = absf(offset) > course.WIDTH+7.5 or chassis.origin.y < track_center.y-2.0 or recovery_time > 0.75
	_sync_physics(delta)

# Free driving has no route, gates, rail projection, or tutorial dependency.
func spawn_free(spawn: Transform3D, velocity: Vector3 = Vector3.ZERO) -> void:
	reset(0.0)
	if rig == null:
		rig = RIDE_SCENE.instantiate() as Ride
		rig.top_level = true
		var hubs: Array[Vector3] = []
		for hub in wheel_origins:
			hubs.append(hub*100.0)
		rig.configure(DATA[slot][3],slot == 0,hubs)
		add_child(rig)
	# Public spawn faces local -Z like a normal Godot actor; physics template faces +Z.
	rig.start_at(spawn.rotated_local(Vector3.UP,PI),velocity,nitro)
	rig.collision_mask = Ride.ROAD_MASK | Ride.BARRIER_MASK
	driving = true
	_sync_physics(0.0)

func drive_free(control: Array, delta: float) -> void:
	if not driving:
		return
	rig.simulate(control[0],control[1],control[2],control[3],control[4],float(DATA[slot][4]),false,delta)
	_sync_physics(delta)

func _sync_physics(_delta: float) -> void:
	nitro = rig.nitro
	steering = rig.steering
	boosting = rig.boosting
	reversing = rig.reversing
	drift_active = rig.drift_active
	drift_angle = rig.drift_angle
	braking = rig.brake_lights
	drift_amount = rig.drift_amount
	barrier_hit = rig.barrier_hit
	speed = Vector2(rig.linear_velocity.x,rig.linear_velocity.z).length()
	global_transform = rig.global_transform.rotated_local(Vector3.UP,PI)
	for i in wheels.size():
		var wheel := wheels[i]
		var physical := rig.road_wheels[i]
		# Both meshes use the same world axle, steering angle and suspension travel.
		# Preserve the model scale (the imported meshes use centimetres).
		wheel.global_transform = Transform3D(physical.global_basis*Basis.from_scale(Vector3(100.0,100.0,-100.0)),physical.global_position)
	for mat in rear_lights:
		mat.emission_energy_multiplier = 1.63 if braking else 0.23

func pose(course, delta: float, yaw: float = 0.0, roll: float = 0.0, height: float = 0.0) -> void:
	var direction: Vector3 = course.forward(distance)
	position = course.point(distance,offset,height)
	rotation.y = course.heading(distance) + angle + yaw
	trim.rotation.x = lerpf(trim.rotation.x, asin(direction.y) * 0.9 + (0.026 if boosting else (-0.027 if braking else 0.0)),1.0-exp(-delta*7.0))
	trim.rotation.z = lerpf(trim.rotation.z,clampf(steering*0.17,-0.105,0.105)+roll,1.0-exp(-delta*7.0))
	wheel_roll = fposmod(wheel_roll + speed * delta / 0.34,TAU)
	for i in wheels.size():
		var wheel := wheels[i]
		var front := wheel_origins[i].z > 0
		wheel.position = wheel_origins[i]
		wheel.rotation = Vector3(wheel_roll, steering if front else 0.0, 0.0)
	for mat in rear_lights:
		mat.emission_energy_multiplier = 1.63 if braking else 0.23

func siren(time: float) -> void:
	for i in beacon.size():
		beacon[i].visible = int(time*8.0+i)%2 == 0
