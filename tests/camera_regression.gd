extends SceneTree
const STEP := 1.0/60.0
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ",label)
func run() -> void:
	var platform = load("res://scenes/player_platform.tscn").instantiate()
	root.add_child(platform)
	platform.set_physics_process(false)
	var car = platform.player
	car.rig.freeze = true
	var camera = platform.camera
	car.speed = 30.0
	car.global_transform = Transform3D(Basis.IDENTITY,Vector3(0,0.11,0))
	camera.follow(car,0.0,0.0,true)
	car.global_rotation.y = -0.52
	camera.follow(car,STEP,0.0)
	var normal_lag := absf(camera.heading.signed_angle_to(-car.global_basis.z,Vector3.UP)) as float
	check(normal_lag>0.20,"ordinary turn shows body yaw before camera catches up")
	var observed: Array[float] = []
	car.drift_active = true
	car.drift_amount = 1.0
	for slip in [20.0,45.0,88.0]:
		car.drift_angle = deg_to_rad(slip)
		var nose: Vector3 = -car.global_basis.z
		car.rig.linear_velocity = nose.rotated(Vector3.UP,deg_to_rad(slip))*30.0
		for frame in 260:
			camera.follow(car,STEP,0.0)
		observed.append(absf(camera.heading.signed_angle_to(nose,Vector3.UP)))
	check(observed[1]>observed[0]+0.2 and observed[2]>observed[1]+0.4,"view angle responds continuously to actual slip")
	check(observed[2]>deg_to_rad(70.0),"no fixed 69/90-degree viewing pose")
	var largest_step := 0.0
	for frame in 1000:
		var yaw := -0.52-float(frame)*0.016
		car.global_basis = Basis(Vector3.UP,yaw)
		car.rig.linear_velocity = (-car.global_basis.z).rotated(Vector3.UP,0.7)*30.0
		car.drift_angle = 0.7
		var before: Vector3 = camera.heading
		camera.follow(car,STEP,0.0)
		largest_step = maxf(largest_step,absf(before.signed_angle_to(camera.heading,Vector3.UP)))
	check(largest_step<deg_to_rad(5.0),"continuous camera yaw across multiple full rotations")
	car.drift_active = false
	car.drift_amount = 0.0
	for frame in 200:
		var before: Vector3 = camera.heading
		camera.follow(car,STEP,0.0)
		largest_step = maxf(largest_step,absf(before.signed_angle_to(camera.heading,Vector3.UP)))
	check(absf(camera.heading.signed_angle_to(-car.global_basis.z,Vector3.UP))<0.02,"gradual return behind car")
	check(largest_step<deg_to_rad(5.0),"no yaw snap on drift exit")
	print("CAMERA slip-view degrees ",rad_to_deg(observed[0])," / ",rad_to_deg(observed[1])," / ",rad_to_deg(observed[2])," maximum yaw step ",rad_to_deg(largest_step))
	platform.queue_free()
	await physics_frame
	print("PASS continuous drift camera" if failures==0 else "FAIL camera")
	quit(0 if failures==0 else 3)
