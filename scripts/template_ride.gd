extends VehicleBody3D

# Adapted from BaseCar.tscn and BaseCar.gd in Car Demo by Manik Sharma (MIT).
const ROAD_MASK := 1
const BARRIER_MASK := 2
const CAR_MASK := 4
const SPAWN_CLEARANCE := 0.11

var road_wheels: Array[VehicleWheel3D] = []
var held_velocity := Vector3.ZERO
var held_spin := Vector3.ZERO
var lateral_speed := 0.0
var forward_speed := 0.0
var drift_amount := 0.0
var rear_release := 0.0
var boosting := false
var brake_lights := false
var nitro := 0.84
var barrier_hit := 0.0
var axle_strength := 6.25
var road_grip := 1.0
var driven_wheel_count := 0
var wheelbase := 2.7
var rail_query := PhysicsShapeQueryParameters3D.new()
var rail_hull := PackedVector3Array()

func configure(tune: Vector3, all_wheel_drive: bool, hubs: Array[Vector3]) -> void:
	mass = tune.x
	axle_strength = tune.y
	road_grip = tune.z
	center_of_mass = Vector3(0.0,0.29,-0.08)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.02
	angular_damp = 0.22
	continuous_cd = true
	var first_hub := hubs[0]
	var corners := AABB(first_hub,Vector3.ZERO)
	for hub in hubs:
		corners = corners.expand(hub)
	wheelbase = corners.size.z
	var body_width := corners.size.x+0.43
	var body_length := wheelbase+1.75
	var body_height := 1.13
	# Use the full vehicle proportions for inertia even though the collision shell sits low.
	inertia = mass/12.0 * Vector3(
		body_height*body_height + body_length*body_length,
		body_width*body_width + body_length*body_length,
		1.24 * (body_width*body_width + body_height*body_height))
	_configure_shell(body_width*0.5,body_length*0.5)
	for index in hubs.size():
		var hub := hubs[index]
		var wheel := get_child(index) as VehicleWheel3D
		wheel.use_as_steering = hub.z > 0
		wheel.use_as_traction = all_wheel_drive or not wheel.use_as_steering
		wheel.wheel_radius = clampf(hub.y,0.302,0.377)
		wheel.wheel_rest_length = 0.22
		wheel.suspension_travel = 0.21
		wheel.suspension_stiffness = 31.0 if wheel.use_as_steering else 34.0
		wheel.suspension_max_force = mass * (5.15 if wheel.use_as_steering else 5.55)
		wheel.damping_compression = 2.15
		wheel.damping_relaxation = 2.95
		wheel.wheel_roll_influence = 0.22
		wheel.position = Vector3(hub.x,hub.y+0.085,hub.z)
		wheel.wheel_friction_slip = 2.60 * road_grip if wheel.use_as_steering else 2.97 * road_grip
		road_wheels.append(wheel)
		driven_wheel_count += int(wheel.use_as_traction)

func _configure_shell(half_width: float, half_length: float) -> void:
	var shell := $CollisionShape3D as CollisionShape3D
	var bevel := 0.34
	var footprint := PackedVector2Array([
		Vector2(-half_width,-half_length+bevel), Vector2(-half_width+bevel,-half_length),
		Vector2(half_width-bevel,-half_length), Vector2(half_width,-half_length+bevel),
		Vector2(half_width,half_length-bevel), Vector2(half_width-bevel,half_length),
		Vector2(-half_width+bevel,half_length), Vector2(-half_width,half_length-bevel)])
	var points := PackedVector3Array()
	for corner in footprint:
		points.append(Vector3(corner.x,0.31,corner.y))
		points.append(Vector3(corner.x,0.87,corner.y))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	shell.shape = shape
	shell.position = Vector3.ZERO
	rail_hull = points
	rail_query.shape = shape
	rail_query.collision_mask = BARRIER_MASK
	rail_query.margin = 0.025
	var surface := PhysicsMaterial.new()
	surface.friction = 0.31
	surface.bounce = 0.0
	physics_material_override = surface

func start_at(spawn: Transform3D, velocity: Vector3, charge: float) -> void:
	collision_layer = CAR_MASK
	# The engine uses this mask for wheel raycasts. The chassis checks rails separately.
	collision_mask = ROAD_MASK
	freeze = false
	PhysicsServer3D.body_set_state(get_rid(),PhysicsServer3D.BODY_STATE_TRANSFORM,spawn)
	global_transform = spawn
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO
	forward_speed = velocity.length()
	lateral_speed = 0
	steering = 0
	engine_force = 0
	brake = 0
	nitro = charge
	rear_release = 0
	drift_amount = 0
	boosting = false
	brake_lights = false
	barrier_hit = 0
	for wheel in road_wheels:
		wheel.brake = 0

func deactivate() -> void:
	freeze = true
	collision_layer = 0
	collision_mask = 0

func set_held(hold: bool) -> void:
	if hold:
		held_velocity = linear_velocity
		held_spin = angular_velocity
		freeze = true
	else:
		freeze = false
		linear_velocity = held_velocity
		angular_velocity = held_spin

func simulate(gas: float, service_brake: float, turn: float, handbrake: bool, boost: bool, limit: float, shoulder: bool, dt: float) -> void:
	var nose := global_basis.z
	var sideways := -global_basis.x
	var velocity := linear_velocity
	forward_speed = velocity.dot(nose)
	lateral_speed = velocity.dot(sideways)
	var pace := maxf(0.0,forward_speed)
	var contact := 0
	var rear_skid := 0.0
	for wheel in road_wheels:
		if wheel.is_in_contact():
			contact += 1
			if not wheel.use_as_steering:
				rear_skid += (1.0-wheel.get_skidinfo())*0.5
	var planar_speed := Vector2(velocity.x,velocity.z).length()
	_process_steer(turn,planar_speed,dt)
	_process_brakes(service_brake,handbrake,turn,pace,shoulder,dt)
	_process_engine(gas,service_brake,boost,pace,limit,contact,dt)
	var drag := 24.0*pace + 0.47*pace*pace
	apply_central_force(-nose * drag * signf(forward_speed))
	if contact > 0 or barrier_hit > 0.0:
		_ground_stability(pace,contact)
	var slip_angle := absf(atan2(lateral_speed,maxf(4.0,pace)))
	var side_slide := smoothstep(0.015,0.095,slip_angle)
	var physical_slide := side_slide * (0.44 + 0.56*rear_skid)
	var carries_drift := rear_release > 0.03 and contact > 1
	var target := physical_slide if carries_drift else 0.0
	drift_amount = move_toward(drift_amount,target,dt*(5.4 if carries_drift else 3.5))
	barrier_hit = maxf(0.0,barrier_hit-dt)

func _ground_stability(pace: float, contact: int) -> void:
	var nose := global_basis.z
	var right := global_basis.x
	var up := global_basis.y
	var spin := angular_velocity
	var support := maxf(minf(1.0,float(contact)*0.50),0.80 if barrier_hit > 0 else 0.0)
	var roll_error := up.cross(Vector3.UP).dot(nose)
	var roll_rate := spin.dot(nose)
	var pitch_rate := spin.dot(right)
	var roll_stiffness := lerpf(7.2,26.0,smoothstep(0.08,0.42,absf(roll_error)))
	var roll_damping := lerpf(3.0,7.4,smoothstep(0.14,0.92,absf(roll_rate)))
	var roll_is_resisted := roll_stiffness*roll_error - roll_damping*roll_rate
	var yaw_rate := spin.dot(up)
	var yaw_resistance := 0.48 + smoothstep(0.75,1.75,absf(yaw_rate))*1.45
	var torque := nose * roll_is_resisted - right * pitch_rate * 1.55 - up * yaw_rate * yaw_resistance
	apply_torque(torque * (mass*support))
	if contact > 1:
		apply_central_force(Vector3.DOWN * minf(1.05*pace*pace,mass*1.6))

func _process_steer(turn: float, pace: float, dt: float) -> void:
	# Bound steering by the lateral acceleration the tires can plausibly support.
	# Planar speed keeps the limit in effect even when the car is already sideways.
	var low_speed_lock := 0.40 / (1.0 + pow(pace/12.5,1.54))
	var grip_acceleration := 12.9 * sqrt(road_grip)
	var road_lock := atan(wheelbase * grip_acceleration / maxf(pace*pace,1.0))
	var lock := minf(low_speed_lock,road_lock * lerpf(1.0,1.28,rear_release))
	var steer_rate := lerpf(1.5,0.56,smoothstep(13.0,39.0,pace)) if absf(turn) > 0.01 else 2.5
	steering = move_toward(steering,turn * lock,steer_rate * dt)

func _process_brakes(service: float, handbrake: bool, turn: float, pace: float, shoulder: bool, dt: float) -> void:
	# A handbrake adds rear-axle braking and progressively unloads rear grip.
	var release_target := 1.0 if handbrake and (absf(turn) > 0.15 or rear_release > 0.24) and pace > 9.6 else 0.0
	rear_release = move_toward(rear_release,release_target,dt*(4.35 if release_target > 0 else 3.7))
	var surface_grip := 0.78 if shoulder else 1.0
	brake_lights = service > 0.10 or handbrake
	for wheel in road_wheels:
		if wheel.use_as_steering:
			wheel.wheel_friction_slip = 2.60 * road_grip * surface_grip
			wheel.brake = service * 65.0
		else:
			wheel.wheel_friction_slip = lerpf(2.97,0.43,rear_release) * road_grip * surface_grip
			wheel.brake = service * 42.0 + rear_release * 25.0
	if shoulder and pace > 0.5:
		apply_central_force(-global_basis.z * minf(0.72*mass,32.0*pace))

func _process_engine(gas: float, service: float, boost: bool, pace: float, limit: float, contact: int, dt: float) -> void:
	var boost_floor := 0.004 if boosting else 0.06
	boosting = boost and gas > 0.15 and service < 0.15 and pace > 9.5 and nitro > boost_floor and contact > 1
	nitro = clampf(nitro + dt*(-0.27 if boosting else 0.058 + drift_amount*0.145),0,1)
	var capped := limit + (9.5 if boosting else 0.0)
	var limiter := 1.0 - smoothstep(capped-5.0,capped+0.2,pace)
	var clean_power := gas * lerpf(1.0,0.64,smoothstep(4.0,65.0,pace)) if service < 0.05 else 0.0
	var power := axle_strength * clean_power + (4.2 if boosting else 0.0)
	engine_force = limiter * power * mass / maxf(1,driven_wheel_count)
	if rear_release > 0.17:
		for wheel in road_wheels:
			if not wheel.use_as_steering:
				wheel.engine_force = 0.0

func receive_impact(course_right: Vector3, from_side: float, strong: bool) -> void:
	var forward_loss := 0.28 if strong else 0.085
	var lateral_kick := 2.25 if strong else 0.85
	var impulse := -global_basis.z * maxf(0.0,forward_speed) * forward_loss
	impulse -= course_right * from_side * lateral_kick
	apply_central_impulse(impulse * mass)

func resolve_rail(outward: Vector3, lane_offset: float, edge: float, grade_speed: float, dt: float) -> void:
	var velocity := linear_velocity
	var travel := Vector3(velocity.x,0.0,velocity.z) * dt
	var projected_extent := 0.0
	var body_basis := global_basis
	for point in rail_hull:
		projected_extent = maxf(projected_extent,(body_basis*point).dot(outward))
	# This contact constraint also covers a chassis rotating into the rail between sweeps.
	var overlap := lane_offset + projected_extent - edge
	if barrier_hit > 0.0 or overlap > -0.26:
		_damp_rail_rebound(grade_speed,dt)
	var inward := -outward
	var normal := inward
	if overlap + travel.dot(outward) < -0.035:
		if travel.length_squared() < 0.00003:
			return
		var space := get_world_3d().direct_space_state
		rail_query.transform = global_transform
		rail_query.motion = travel
		var sweep := space.cast_motion(rail_query)
		rail_query.motion = Vector3.ZERO
		if sweep.size() != 2 or sweep[0] >= 1.0:
			return
		rail_query.transform = global_transform.translated(travel*minf(1.12,sweep[1]+0.052))
		var hit := space.get_rest_info(rail_query)
		if hit.is_empty():
			return
		var surface: Vector3 = hit.normal
		if absf(surface.y) > 0.50:
			return
		surface.y = 0.0
		surface = surface.normalized()
		if surface.dot(inward) < 0.0:
			surface = -surface
		if surface.dot(inward) > 0.70:
			normal = surface
	var into_rail := -velocity.dot(normal)
	var restore_speed := minf(maxf(overlap-0.015,0.0)*8.0,1.75)
	var correction := into_rail + maxf(into_rail*0.04,restore_speed)
	if correction <= 0.0:
		return
	# Remove only movement into the rail, with modest tangential friction during impact.
	var tangent := velocity.slide(normal)
	tangent.y = 0.0
	var friction := tangent.limit_length(maxf(into_rail,0.0)*0.08)
	apply_central_impulse((normal*correction-friction)*mass)
	if into_rail > 1.45:
		barrier_hit = 0.40

func _damp_rail_rebound(grade_speed: float, dt: float) -> void:
	# A rail blow dissipates roll and pitch energy at the chassis, while leaving yaw free.
	var settle := 1.0 - exp(-32.0*dt)
	var nose := global_basis.z
	var axle := global_basis.x
	var spin := angular_velocity
	var tilt_impulse := nose * spin.dot(nose)*inertia.z + axle * spin.dot(axle)*inertia.x
	apply_torque_impulse(-tilt_impulse*settle)
	var upward_excess := maxf(0.0,linear_velocity.y-grade_speed-0.15)
	apply_central_impulse(Vector3.DOWN * upward_excess * mass * settle)
