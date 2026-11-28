extends SceneTree

const STEP := 1.0/60.0
var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> bool:
	if not ok:
		failed = true
		printerr("FAIL ",label)
	return ok

func tick(car, gas: float, brake: float, turn: float, handbrake: bool, frames: int) -> void:
	for i in frames:
		await physics_frame
		car.drive_free([gas,brake,turn,handbrake,false],STEP)

func touch(index: int, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = down
	root.push_input(event,true)

func run() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var collision := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(2000,1,2000)
	collision.shape = slab
	floor_body.add_child(collision)
	floor_body.position.y = -0.5
	root.add_child(floor_body)
	for slot in 5:
		var car = load("res://scripts/vehicle.gd").new()
		root.add_child(car)
		car.configure(slot,true)
		car.spawn_free(Transform3D(Basis.IDENTITY,Vector3(0,0.11,0)),Vector3(0,0,-32))
		var heading := car.global_rotation.y as float
		var rotation := 0.0
		var max_slip := 0.0
		var max_lift := 0.0
		var max_drift_seconds := 0.0
		var drift_seconds := 0.0
		var path_length := 0.0
		var previous: Vector3 = car.global_position
		var side := 1.0 if slot%2==0 else -1.0
		for frame in 1800:
			await physics_frame
			var entry := frame>29
			var hb := entry and frame<52
			car.drive_free([0.0 if hb else 1.0,0.0,side if entry else 0.0,hb,false],STEP)
			rotation += angle_difference(heading,car.global_rotation.y)
			heading = car.global_rotation.y
			path_length += previous.distance_to(car.global_position)
			previous = car.global_position
			max_slip = maxf(max_slip,absf(car.drift_angle))
			max_lift = maxf(max_lift,car.global_position.y)
			drift_seconds = drift_seconds+STEP if car.drift_active else 0.0
			max_drift_seconds = maxf(max_drift_seconds,drift_seconds)
			if frame in [75,210,360]:
				for i in car.wheels.size():
					var physical: VehicleWheel3D = car.rig.road_wheels[i]
					var visible_wheel: Node3D = car.wheels[i]
					check(visible_wheel.global_position.distance_to(physical.global_position)<0.002,"suspension mesh matches physical wheel")
					check(visible_wheel.global_basis.x.normalized().dot(physical.global_basis.x.normalized())>0.999,"visible axle and actual steering axle agree")
					check(visible_wheel.global_basis.determinant()>0.0,"model wheel coordinate handedness")
			if absf(rotation)>TAU*1.10 and max_drift_seconds>4.0:
				break
		print("CAR ",slot," real rotation ",snappedf(rad_to_deg(rotation),.1),"° slip ",snappedf(rad_to_deg(max_slip),.1),"° drift ",snappedf(max_drift_seconds,.1),"s path ",snappedf(path_length,.1),"m")
		check(rotation*side < -TAU,"full circle in input direction, not a quarter-turn animation")
		check(max_drift_seconds>4.0 and max_slip>deg_to_rad(20.0),"continuous physical sideslip")
		check(max_lift<0.45,"no airborne drift")
		check(path_length>100.0,"car carries translational momentum")
		await tick(car,0.5,0.0,-side*0.5,false,55)
		await tick(car,0.6,0.0,0.0,false,170)
		check(not car.drift_active and absf(car.drift_angle)<deg_to_rad(9.0),"countersteer and release restore grip")
		car.spawn_free(Transform3D(Basis.IDENTITY,Vector3(0,.11,0)),Vector3(0,0,-6.0))
		await tick(car,0.0,1.0,0.0,false,215)
		check(car.reversing and car.rig.forward_speed < -3.0,"held brake selects reverse")
		await tick(car,1.0,0.0,0.0,false,190)
		check(not car.reversing and car.rig.forward_speed>3.0,"gas recovers forward gear")
		car.queue_free()
		await physics_frame

	# A rotated, translated host without course/main proves the prefab has no route dependency.
	var host := Node3D.new()
	host.transform = Transform3D(Basis(Vector3.UP,0.7),Vector3(120,0,80))
	root.add_child(host)
	var platform = load("res://scenes/player_platform.tscn").instantiate()
	host.add_child(platform)
	await create_timer(0.3).timeout
	check(platform.player.global_position.distance_to(Vector3(120,0,80))<0.8,"portable scene respects host spawn transform")
	var controls: Dictionary = {}
	for item in platform.ui.clickable:
		controls[item.id] = item.area.get_center()
	check(controls.has("gas") and controls.has("left"),"standalone touch HUD is live")
	if controls.has("gas") and controls.has("left"):
		touch(1,controls.gas,true)
		await create_timer(2.5).timeout
		var before := -platform.player.global_basis.z as Vector3
		touch(2,controls.left,true)
		await create_timer(0.6).timeout
		var after := -platform.player.global_basis.z as Vector3
		check(before.signed_angle_to(after,Vector3.UP)>0.08,"multi-touch steers standalone player")
		platform._command("pause")
		platform._command("retry")
		check(not platform.paused and platform.ui.pressed.is_empty(),"respawn clears pause and held fingers")
		await create_timer(0.2).timeout
		check(platform.player.rig.linear_velocity.length()<1.0,"reset clears velocity")
		platform._command("next_car")
		check(platform.player.slot==1 and platform.player.driving,"in-map car switching creates working physics")
	platform.update_speed_effect(1.0,false)
	check(not platform.speed_view.visible,"speed overlay off while inactive")
	platform.player.speed = 50.0
	platform.update_speed_effect(1.0,true)
	check(platform.speed_view.visible and platform.effect_strength>0.5,"speed overlay starts above threshold")
	host.queue_free()
	await physics_frame
	print("FAILURES" if failed else "PASS: 5-car circles, grip recovery, reverse, wheel alignment and standalone multi-touch")
	quit(3 if failed else 0)
