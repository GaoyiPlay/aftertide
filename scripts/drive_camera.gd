extends Camera3D

const Car = preload("res://scripts/vehicle.gd")
const Ride = preload("res://scripts/template_ride.gd")

var heading := Vector3.FORWARD
var drift_blend := 0.0
var lateral_offset := 0.0
var camera_bank := 0.0
var clearance := 1.0
var drift_elapsed := 0.0
var drift_was_active := false
var entry_kick := 0.0
var impact_time := 0.0
var road_phase := 0.0
var filtered_velocity := Vector3.ZERO
var load_spring := Vector3.ZERO
var obstruction := PhysicsShapeQueryParameters3D.new()

func _ready() -> void:
	var probe := SphereShape3D.new()
	probe.radius = 0.22
	obstruction.shape = probe
	obstruction.collision_mask = Ride.ROAD_MASK | Ride.BARRIER_MASK

func follow(car: Car, delta: float, impact: float, snap: bool = false) -> void:
	var chassis := car.global_transform
	var nose := -chassis.basis.z
	var flat_nose := Vector3(nose.x,0.0,nose.z)
	if flat_nose.length_squared() < 0.025:
		flat_nose = heading
	flat_nose = flat_nose.normalized()
	var velocity: Vector3 = car.rig.linear_velocity if car.driving else Vector3.ZERO
	var slip: float = car.rig.lateral_speed if car.driving else 0.0
	var active := car.drift_active and car.speed>2.5
	var entering := active and not drift_was_active
	if snap:
		heading = flat_nose
		drift_blend = 0.0
		lateral_offset = 0.0
		camera_bank = 0.0
		drift_elapsed = 0.0
		entry_kick = 0.0
		impact_time = 0.0
		road_phase = 0.0
		filtered_velocity = velocity
		load_spring = Vector3.ZERO
	elif entering:
		drift_elapsed = 0.0
		entry_kick = 1.0
	drift_was_active = active
	drift_elapsed += delta if active else 0.0

	# Retain the pre-drift viewing direction briefly, then track momentum with a soft yaw catch-up.
	var follow_direction := flat_nose
	var response := 5.3
	if active:
		var travel := Vector3(velocity.x,0.0,velocity.z)
		if travel.length_squared()>25.0:
			var travel_direction := travel.normalized()
			var slip_yaw := travel_direction.signed_angle_to(flat_nose,Vector3.UP)
			follow_direction = travel_direction.rotated(Vector3.UP,slip_yaw*0.16)
		response = 0.0 if drift_elapsed<0.25 else lerpf(1.5,2.4,smoothstep(0.3,1.8,absf(car.drift_angle)))
	elif drift_blend>0.03:
		response = 2.6
	var angle := heading.signed_angle_to(follow_direction,Vector3.UP)
	var yaw_step := angle*(1.0-exp(-response*delta))
	heading = heading.rotated(Vector3.UP,yaw_step).normalized()
	var heading_error := heading.signed_angle_to(flat_nose,Vector3.UP)
	var max_error := deg_to_rad(24.0)
	if not active and drift_blend<0.003 and absf(heading_error)>max_error:
		heading = flat_nose.rotated(Vector3.UP,-signf(heading_error)*max_error)

	var target_focus := maxf(0.74,car.drift_amount) if active else 0.0
	var focus_rate := 18.0 if target_focus>drift_blend else 3.2
	var blend := 1.0 if snap else 1.0-exp(-delta*9.0)
	drift_blend = lerpf(drift_blend,target_focus,1.0-exp(-delta*focus_rate))
	lateral_offset = lerpf(lateral_offset,clampf(-slip*0.025,-0.24,0.24)*drift_blend,blend)
	var turn_load := heading.signed_angle_to(flat_nose,Vector3.UP)
	camera_bank = lerpf(camera_bank,clampf(-turn_load*0.024,-0.015,0.015),blend)
	entry_kick = move_toward(entry_kick,0.0,delta*4.5)
	impact_time += delta
	var side := heading.cross(Vector3.UP)
	var pace := smoothstep(8.0,52.0,car.speed)
	var back := lerpf(4.88,5.49,pace) - 0.74*drift_blend
	var height := lerpf(1.75,2.02,pace) - 0.16*drift_blend
	var pitch := clampf(nose.y,-0.22,0.22)
	# A short shoulder nudge on entry conveys load transfer without continual vibration.
	var nudge := entry_kick*0.045
	var hit := sin(impact_time*29.0)*impact*0.04
	# Tiny distance-driven suspension pulses and acceleration load, independent of drift.
	# Amplitude stays centimetric. No constant screen-space drift shake.
	road_phase += car.speed*delta
	var road_amplitude := lerpf(0.003,0.020,smoothstep(14.0,52.0,car.speed))
	var road_pulse := (sin(road_phase*2.3)*0.65+sin(road_phase*5.7)*0.35)*road_amplitude
	var acceleration := (velocity-filtered_velocity)/maxf(delta,0.001) if not snap else Vector3.ZERO
	filtered_velocity = velocity
	var load_target := -acceleration.limit_length(12.0)*0.006
	load_spring = load_spring.lerp(load_target,1.0-exp(-delta*12.0))
	var eye := chassis.origin-heading*back+side*(lateral_offset+nudge+hit+road_pulse*0.30)+load_spring
	eye.y += road_pulse
	eye.y += height-pitch*back*0.56-entry_kick*0.042
	var pivot := chassis.origin+Vector3.UP*1.17
	var clear_fraction := _sweep(pivot,eye)
	if clear_fraction<0.66:
		eye.y += 1.08
		clear_fraction = _sweep(pivot,eye)
	clearance = clear_fraction if snap or clear_fraction<clearance else lerpf(clearance,clear_fraction,blend)
	eye = pivot.lerp(eye,clearance)

	var look_ahead := lerpf(lerpf(3.85,5.45,pace),0.85,drift_blend)
	var focus := chassis.origin+heading*look_ahead+Vector3.UP*(0.90+pitch*look_ahead*0.40)
	var looking := (focus-eye).normalized()
	global_transform = Transform3D(Basis.looking_at(looking,Vector3.UP).rotated(looking,camera_bank+hit*0.04),eye)
	var target_fov := lerpf(58.0,63.0,pace)-drift_blend*6.0+(4.0 if car.boosting else 0.0)
	var zoom_rate := 18.0 if target_fov<fov and active else 3.6
	fov = target_fov if snap else lerpf(fov,target_fov,1.0-exp(-zoom_rate*delta))

func _sweep(pivot: Vector3, eye: Vector3) -> float:
	obstruction.transform = Transform3D(Basis.IDENTITY,pivot)
	obstruction.motion = eye-pivot
	var fractions := get_world_3d().direct_space_state.cast_motion(obstruction)
	return fractions[0] if fractions.size()==2 else 1.0
