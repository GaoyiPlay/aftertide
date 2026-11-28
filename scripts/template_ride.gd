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
var drift_angle := 0.0
var throttle_load := 0.0
var drift_rotation := 0.0
var previous_heading := 0.0
var travel_heading := 0.0
var travel_yaw_rate := 0.0
var rear_release := 0.0
var drift_active := false
var drift_direction := 0.0
var drift_age := 0.0
var drift_settle := 0.0
var handbrake_time := 0.0
var handbrake_held := false
var reversing := false
var reverse_wait := 0.0
var service_demand := 0.0
var drive_demand := 0.0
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
	drift_active = false
	drift_direction = 0
	drift_age = 0
	drift_settle = 0
	handbrake_time = 0
	handbrake_held = false
	reversing = false
	reverse_wait = 0
	drive_demand = 0
	service_demand = 0
	held_velocity = Vector3.ZERO
	held_spin = Vector3.ZERO
	drift_amount = 0
	drift_angle = 0
	throttle_load = 0
	drift_rotation = 0
	previous_heading = atan2(spawn.basis.z.x,spawn.basis.z.z)
	travel_heading = atan2(velocity.x,velocity.z) if velocity.length()>1.0 else previous_heading
	travel_yaw_rate = 0.0
	boosting = false
	brake_lights = false
	barrier_hit = 0
	for wheel in road_wheels:
		wheel.brake = 0
		wheel.engine_force = 0
	sleeping = false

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
	for wheel in road_wheels:
		if wheel.is_in_contact():
			contact += 1
	var planar_speed := Vector2(velocity.x,velocity.z).length()
	if planar_speed>2.0:
		var current_travel := atan2(velocity.x,velocity.z)
		var measured_rate := angle_difference(travel_heading,current_travel)/maxf(dt,0.001)
		travel_yaw_rate = lerpf(travel_yaw_rate,clampf(measured_rate,-6.0,6.0),1.0-exp(-dt*16.0))
		travel_heading = current_travel
	handbrake_held = handbrake
	_process_pedals(gas,service_brake,handbrake,planar_speed,dt)
	_process_steer(turn,planar_speed,dt)
	_process_drift(gas,turn,handbrake,planar_speed,contact,dt)
	_process_brakes(service_demand,handbrake,pace,shoulder)
	_process_engine(gas,service_demand,boost,pace,limit,contact,dt)
	var drag := 24.0*absf(forward_speed) + 0.47*forward_speed*forward_speed
	apply_central_force(-nose * drag * signf(forward_speed))
	if contact > 0 or barrier_hit > 0.0:
		_ground_stability(pace,contact)
	drift_angle = atan2(-lateral_speed,forward_speed) if planar_speed>1.0 else 0.0
	var slip_angle := absf(drift_angle)
	var side_slide := smoothstep(deg_to_rad(6.0),deg_to_rad(24.0),slip_angle)
	var carries_drift := drift_active and contact > 1
	var target := side_slide if carries_drift else 0.0
	drift_amount = move_toward(drift_amount,target,dt*(5.5 if carries_drift else 2.5))
	barrier_hit = maxf(0.0,barrier_hit-dt)

func _process_pedals(gas: float, pedal: float, handbrake: bool, planar_speed: float, dt: float) -> void:
	var wants_reverse := pedal > 0.15 and gas < 0.10 and not handbrake
	if not reversing:
		if wants_reverse and forward_speed < 0.45 and planar_speed < 1.25:
			reverse_wait += dt
			reversing = reverse_wait > 0.22
		else:
			reverse_wait = 0.0
	elif gas > 0.10 and forward_speed > -0.45:
		reversing = false
		reverse_wait = 0.0
	service_demand = gas if reversing else pedal
	drive_demand = -pedal if reversing else gas
	if service_demand > 0.05:
		drive_demand = 0.0

func _process_drift(gas: float, turn: float, handbrake: bool, pace: float, contact: int, dt: float) -> void:
	var entry := handbrake and not drift_active and absf(turn)>0.15 and forward_speed>7.0 and contact>1 and not reversing and service_demand<0.25
	if entry:
		drift_active = true
		drift_direction = signf(turn)
		drift_age = 0.0
		drift_settle = 0.0
		handbrake_time = 0.0
		drift_rotation = 0.0
	var heading := atan2(global_basis.z.x,global_basis.z.z)
	if drift_active:
		drift_rotation += angle_difference(previous_heading,heading)
	previous_heading = heading
	if not drift_active:
		rear_release = move_toward(rear_release,0.0,dt*1.65)
		return
	drift_age += dt
	handbrake_time = handbrake_time+dt if handbrake else 0.0
	var sideslip := atan2(-lateral_speed,forward_speed)
	var countersteering := turn*drift_direction < -0.15
	# End only after grip has actually recovered, braking, or lost momentum.
	# There is no elapsed-time, heading, quarter-turn or lap limit.
	var recovered := not handbrake and absf(sideslip)<deg_to_rad(5.0)
	drift_settle = drift_settle+dt if recovered and drift_age>0.40 else 0.0
	if pace < 2.2 or reversing or service_demand > 0.25 or drift_settle>0.65:
		drift_active = false
		return
	var release := 1.0 if handbrake else (0.94 if gas>0.15 else 0.88)
	if countersteering or (not handbrake and absf(turn)<0.10):
		release = 0.14
	rear_release = move_toward(rear_release,release,dt*(2.6 if release<rear_release else 4.8))
	if contact < 2:
		return
	# Wheel geometry determines the requested curvature. Torque assists the tire solver,
	# but never sets body heading or velocity, and never rotates toward the course.
	var road_angle := 0.0
	var front_count := 0
	for wheel in road_wheels:
		if wheel.use_as_steering:
			road_angle += wheel.steering
			front_count += 1
	road_angle /= maxf(1,front_count)
	var yaw_rate := angular_velocity.dot(global_basis.y)
	# Desired slip comes from the actual front wheel lock, not a fixed 90-degree pose.
	var desired_slip := clampf(absf(road_angle)*lerpf(1.3,3.0,smoothstep(8.0,32.0,pace)),0.0,1.12)
	var slip_error := desired_slip-sideslip*drift_direction
	var target_yaw := travel_yaw_rate-drift_direction*slip_error*2.8
	if countersteering:
		target_yaw = pace*tan(road_angle)/wheelbase*0.65
	var torque := clampf((target_yaw-yaw_rate)*10.0,-8.0,8.0)*inertia.y
	apply_torque(global_basis.y*torque)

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
	var yaw_resistance := (0.22 if drift_active else 0.48) + smoothstep(1.2,2.5,absf(yaw_rate))*1.45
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
	var grip_lock := minf(low_speed_lock,road_lock)
	var lock := lerpf(grip_lock,clampf(low_speed_lock*2.4,0.16,0.52),rear_release)
	var steer_rate := lerpf(1.5,0.56,smoothstep(13.0,39.0,pace)) if absf(turn) > 0.01 else 2.5
	steering = move_toward(steering,-turn * lock,steer_rate * dt)
	# Ackermann: the inside front wheel describes a smaller radius than the outside.
	for wheel in road_wheels:
		if wheel.use_as_steering:
			var radius := wheelbase/maxf(absf(tan(steering)),0.0001)
			wheel.steering = signf(steering)*atan(wheelbase/maxf(0.7,radius-signf(steering)*wheel.position.x))

func _process_brakes(service: float, handbrake: bool, pace: float, shoulder: bool) -> void:
	var surface_grip := 0.78 if shoulder else 1.0
	brake_lights = service > 0.10 or handbrake
	for wheel in road_wheels:
		if wheel.use_as_steering:
			wheel.wheel_friction_slip = lerpf(2.60,0.72,rear_release) * road_grip * surface_grip
			wheel.brake = service * 65.0
		else:
			wheel.wheel_friction_slip = lerpf(2.97,0.44,rear_release) * road_grip * surface_grip
			var locking := 21.0 if handbrake_time<0.24 else 1.8
			var parking_brake := locking*rear_release if drift_active else 70.0
			wheel.brake = service*42.0 + (parking_brake if handbrake else 0.0)
	if shoulder and pace > 0.5:
		apply_central_force(-global_basis.z * minf(0.72*mass,32.0*pace))

func _process_engine(gas: float, service: float, boost: bool, pace: float, limit: float, contact: int, dt: float) -> void:
	var boost_floor := 0.004 if boosting else 0.06
	boosting = boost and gas > 0.15 and service < 0.15 and pace > 9.5 and nitro > boost_floor and contact > 1 and not reversing
	nitro = clampf(nitro + dt*(-0.27 if boosting else 0.058 + drift_amount*0.145),0,1)
	var capped := 6.5 if reversing else limit + (9.5 if boosting else 0.0)
	var drive_speed := maxf(0.0,-forward_speed) if reversing else pace
	var limiter := 1.0-smoothstep(maxf(1.0,capped-3.5),capped+0.2,drive_speed)
	throttle_load = move_toward(throttle_load,drive_demand,dt*(2.4 if absf(drive_demand)>absf(throttle_load) else 4.2))
	var clean_power := throttle_load * lerpf(1.0,0.64,smoothstep(4.0,65.0,drive_speed))
	var power := axle_strength * clean_power * (0.57 if reversing else 1.0)
	power += 4.2 if boosting else 0.0
	engine_force = limiter * power * mass / maxf(1,driven_wheel_count)
	# A power-slide keeps drive torque available as the built-in friction solver
	# saturates sideways. Force remains chassis-local, contact-dependent and speed-limited.
	if drift_active and contact>1 and not handbrake_held and not reversing and service<0.1:
		var slide_drive := maxf(0.0,throttle_load)*axle_strength*0.85*rear_release*limiter
		apply_central_force(global_basis.z*mass*slide_drive)
	# The engine ignores a wheel brake whenever that wheel also receives engine force.
	for wheel in road_wheels:
		if handbrake_held and not wheel.use_as_steering:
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
