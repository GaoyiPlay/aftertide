extends Camera3D

const Car = preload("res://scripts/vehicle.gd")
const Ride = preload("res://scripts/template_ride.gd")

var heading := Vector3.FORWARD
var drift_blend := 0.0
var lateral_offset := 0.0
var camera_bank := 0.0
var shake_clock := 0.0
var clearance := 1.0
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
	if flat_nose.length_squared() > 0.025:
		heading = flat_nose.normalized()
	var side := heading.cross(Vector3.UP)
	var pace := smoothstep(8.0,52.0,car.speed)
	var slip: float = car.rig.lateral_speed if car.driving else 0.0
	var yaw_rate: float = absf(car.rig.angular_velocity.y) if car.driving else 0.0
	var drift := clampf(car.drift_amount,0.0,1.0)
	var blend := 1.0 if snap else 1.0-exp(-delta*9.0)
	drift_blend = lerpf(drift_blend,drift,blend)
	lateral_offset = lerpf(lateral_offset,clampf(-slip*0.054,-0.32,0.32)*drift,blend)
	camera_bank = lerpf(camera_bank,clampf(chassis.basis.x.y*0.11,-0.026,0.026)*drift,blend)
	shake_clock = 0.0 if snap else shake_clock+delta

	var back := lerpf(4.88,5.49,pace) - 0.72*drift_blend
	var height := lerpf(1.75,2.02,pace) - 0.17*drift_blend
	var pitch := clampf(nose.y,-0.22,0.22)
	var shake := drift_blend * (0.38 + 0.62*smoothstep(0.8,6.0,absf(slip)+yaw_rate*0.65))
	var rattle := sin(shake_clock*TAU*8.2)*0.68 + sin(shake_clock*TAU*13.4)*0.32
	var bob := sin(shake_clock*TAU*10.6)*0.69 + sin(shake_clock*TAU*16.1)*0.31
	var hit := sin(shake_clock*35.0)*impact
	var eye := chassis.origin - heading*back + side*(lateral_offset + rattle*0.084*shake + hit*0.10)
	eye.y += height - pitch*back*0.56 + bob*0.054*shake
	var pivot := chassis.origin + Vector3.UP*1.17
	var clear_fraction := _sweep(pivot,eye)
	if clear_fraction < 0.66:
		# Lift over nearby geometry before shortening far enough to frame the inside of the car.
		eye.y += 1.08
		clear_fraction = _sweep(pivot,eye)
	clearance = clear_fraction if snap or clear_fraction < clearance else lerpf(clearance,clear_fraction,blend)
	eye = pivot.lerp(eye,clearance)

	var look_ahead := lerpf(3.85,5.45,pace)
	var focus := chassis.origin + heading*look_ahead + Vector3.UP*(0.90 + pitch*look_ahead*0.40)
	var looking := (focus-eye).normalized()
	var bank := camera_bank + bob*0.013*shake + hit*0.009
	global_transform = Transform3D(Basis.looking_at(looking,Vector3.UP).rotated(looking,bank),eye)
	var target_fov := lerpf(58.0,63.0,pace) + drift_blend*3.3 + (4.0 if car.boosting else 0.0)
	fov = lerpf(fov,target_fov,blend)

func _sweep(pivot: Vector3, eye: Vector3) -> float:
	obstruction.transform = Transform3D(Basis.IDENTITY,pivot)
	obstruction.motion = eye - pivot
	var fractions := get_world_3d().direct_space_state.cast_motion(obstruction)
	return fractions[0] if fractions.size() == 2 else 1.0
