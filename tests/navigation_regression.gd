extends SceneTree
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ",label)
func click_ui(ui, id: String) -> void:
	for item in ui.clickable:
		if item.id==id:
			var event:=InputEventScreenTouch.new()
			event.index=7
			event.position=item.area.get_center()
			event.pressed=true
			ui._input(event)
			return
	check(false,"UI entry missing: "+id)
func run() -> void:
	var main=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene=main
	main.flow_test=true
	main.selected=4
	await create_timer(0.3).timeout
	click_ui(main.ui,"test_map")
	await create_timer(0.5).timeout
	check(current_scene.name=="VehicleTestGround","main menu opens real test scene")
	if current_scene.name=="VehicleTestGround":
		var platform=current_scene.platform
		check(platform.player.slot==4,"test scene carries selected model")
		check(platform.ui.game==platform,"test HUD targets self-contained player platform")
		var facing: Vector3=-platform.player.global_basis.z
		platform.ui.pressed[8]="gas"
		await create_timer(3.5).timeout
		var yaw:=facing.signed_angle_to(-platform.player.global_basis.z,Vector3.UP)
		check(absf(yaw)<0.025 and platform.player.speed>7.0,"free map accelerates without automatic steering")
		platform.ui.pressed.erase(8)
		platform.ui.pressed[9]="right"
		platform.ui.pressed[10]="drift"
		await create_timer(0.35).timeout
		check(platform.player.drift_active,"coasting with touch direction and handbrake enters drift")
		platform._command("pause")
		await create_timer(0.1).timeout
		click_ui(platform.ui,"retry")
		await create_timer(0.2).timeout
		check(not platform.paused and platform.ui.pressed.is_empty(),"test map pause-retry resets touch and physics")
		platform._command("pause")
		await create_timer(0.1).timeout
		click_ui(platform.ui,"back")
		await create_timer(0.5).timeout
		check(current_scene.name=="Aftertide" and current_scene.mode=="menu","pause menu returns to main menu")
	current_scene.queue_free()
	await physics_frame
	print("PASS menu → free map → drift → retry → menu" if failures==0 else "FAIL navigation")
	quit(0 if failures==0 else 3)
