extends Node3D

const Course = preload("res://scripts/course.gd")
const Car = preload("res://scripts/vehicle.gd")
const Interface = preload("res://scripts/interface.gd")
const Trails = preload("res://scripts/trails.gd")
const STAGES := [
	["转向 · 旧城匝道","按住油门，接近弯道后松一下油门，再顺弯转向。","沿道路通过信标，留出空间让车身回正。"],
	["漂移 · 连续弯","先转向，再同时按住漂移键，感受车尾向外滑。","保持约一秒，出弯松开漂移键并回正。"],
	["氮气 · 高速直道","保持油门，车身回正后按住氮气。","持续喷射约一秒。漂移和正常驾驶都能恢复氮气。"],
	["前往北脊","沿标线驶入山路，过弯前减速。","林澈在前方等你。"],
	["追击 · 漂移闪避","追击车并线时，朝空车道转向并按住漂移。","等到侧撞预警再行动，同时观察警车所在的一侧。"],
	["追击 · 氮气脱离","接到侧撞预警后，保持油门并用氮气拉开距离。","在直线段喷射。进弯前松开氮气。"],
	["追击 · 反制","追击车并排时，转向警车所在的一侧。","用车身侧面接触并使追击车失去行动能力。"],
	["驶入湾汐市","跟上林澈，沿海湾引道驶向第七码头。","追击信号已消失，比赛入口在港区。"]
]
const SAVE_PATH := "user://aftertide.cfg"
var course := Course.new()
var camera := Camera3D.new()
var dome := MeshInstance3D.new()
var ui := Interface.new()
var fx := Trails.new()
var animator := AnimationPlayer.new()
var player
var friend
var police
var sounds: Dictionary = {}
var vehicle_data := Car.DATA
var mode := "menu"
var selected := 0
var completed := false
var best_seconds := 0.0
var paused := false
var stage := 0
var goals: Array[float] = []
var race_goals: Array[float] = []
var start_at := 35.0
var stage_start := 35.0
var stage_clock := 0.0
var skill_time := 0.0
var pass_ready := false
var elapsed := 0.0
var integrity := 100.0
var threat_level := 0.0
var threat_side := 1.0
var pursuit_elapsed := -1.0
var threat_target := 0.0
var threat_start_offset := 0.0
var pursuit_gap := -19.0
var boost_escape := 0.0
var destroyed := false
var crash_time := 0.0
var impact_previous := false
var toast := ""
var toast_timer := 0.0
var objective_title := ""
var objective_hint := ""
var objective_secondary := ""
var objective_step := ""
var race_clock := 0.0
var race_start_count := 0.0
var race_finished := false
var result_title := ""
var result_subtitle := ""
var result_detail := ""
var film_id := ""
var film_title := ""
var film_speaker := ""
var film_caption := ""
var film_bars := 1.0
var film_clock := 0.0
var film_begin := 0.0
var film_lead := 0.0
var film_friend := 0.0
var film_police := 0.0
var film_police_offset := 0.0
var film_snapped := false
var shot_number := -1
var camera_shake := 0.0

func _ready() -> void:
	_read_save()
	add_child(course)
	course.build()
	goals.assign([course.marks[4]-10.0,course.marks[6]-17.0,course.marks[8]-18.0,course.marks[10]-12.0,
		course.marks[12]+10.0,course.marks[14]+18.0,course.marks[17]-9.0,course.marks[24]-16.0])
	race_goals.assign([course.marks[22]+10.0,course.marks[23]+21.0,course.marks[24]+40.0,course.marks[25]-14.0])
	for i in goals.size():
		course.gate(goals[i],["TURN","SLIP","BOOST","RIDGE","DODGE","GAP","CLEAR","PIER 07"][i])
	for i in race_goals.size():
		course.gate(race_goals[i],"PIER / %02d" % (i+1))
	add_child(fx)
	camera.near = 0.14
	camera.far = 1140.0
	camera.fov = 65
	add_child(camera)
	camera.make_current()
	_build_sky()
	var canvas := CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.game = self
	ui.command.connect(_command)
	add_child(animator)
	animator.animation_finished.connect(_film_finished)
	_setup_audio()
	_show_menu()
	if DisplayServer.get_name() == "headless" and "--flow-test" in OS.get_cmdline_user_args():
		call_deferred("_begin_flow_test")
	elif "--race-scene" in OS.get_cmdline_user_args() and OS.is_debug_build():
		_begin_tutorial()

func _build_sky() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1075.0
	sphere.height = 2150.0
	sphere.radial_segments = 40
	sphere.rings = 18
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/sky-dome.gdshader")
	mat.set_shader_parameter("panorama",preload("res://assets/dusk-panorama.jpg"))
	dome.mesh = sphere
	dome.material_override = mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.ignore_occlusion_culling = true
	add_child(dome)

func _exit_tree() -> void:
	for sound in sounds.values():
		if is_instance_valid(sound):
			sound.stop()

func _setup_audio() -> void:
	for key in ["engine","turbine","score","gate","impact","siren"]:
		var audio := AudioStreamPlayer.new()
		var stream := (load("res://assets/%s.wav"%key) as AudioStreamWAV).duplicate() as AudioStreamWAV
		var loop: bool = key in ["engine","turbine","score","siren"]
		if loop:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = stream.data.size()/2
		if DisplayServer.get_name() != "headless":
			audio.stream = stream
		audio.volume_db = -55.0 if loop else (-16.0 if key == "impact" else -12.0)
		add_child(audio)
		sounds[key] = audio
		if loop:
			audio.play()
	sounds.score.volume_db = -23

func _sound_update(delta: float) -> void:
	var volume := -18.0 if mode in ["play","race","film"] and not paused else -44.0
	var target_pitch: float = 0.68 + player.speed*0.042
	var gear := floorf(player.speed/11.0)
	target_pitch -= gear*0.20
	sounds.engine.pitch_scale = lerpf(sounds.engine.pitch_scale,target_pitch,delta*6.0)
	var rates := {"engine":volume,"turbine":-17.0 if player.boosting and not paused else -60.0,
		"score":-23.0 if mode in ["menu","results","film","garage"] else -34.0,
		"siren":lerpf(-59,-21,threat_level) if mode in ["play","film"] and not paused else -59}
	for key in rates:
		sounds[key].volume_db = lerpf(sounds[key].volume_db,rates[key],minf(1.0,delta*8.0))

func _read_save() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) == OK:
		selected = clampi(int(file.get_value("progress","vehicle",0)),0,Car.DATA.size()-1)
		completed = bool(file.get_value("progress","completed",false))
		best_seconds = maxf(0.0,float(file.get_value("progress","best_seconds",0.0)))

func _save() -> void:
	if flow_test:
		return
	var file := ConfigFile.new()
	file.set_value("progress","vehicle",selected)
	file.set_value("progress","completed",completed)
	file.set_value("progress","best_seconds",best_seconds)
	file.save(SAVE_PATH)

func _spawn(slot: int, detailed: bool) -> Node3D:
	var car := Car.new()
	add_child(car)
	car.configure(slot,detailed)
	return car

func _configure_vehicles() -> void:
	for actor in [player,friend,police]:
		if is_instance_valid(actor):
			actor.end_driving()
			actor.hide()
			actor.queue_free()
	player = _spawn(selected,true)
	friend = _spawn(2 if selected != 2 else 3,false)
	police = _spawn(5,false)
	friend.hide()
	police.hide()

func _show_menu() -> void:
	mode = "menu"
	animator.stop()
	paused = false
	threat_level = 0
	fx.clear()
	course.show_gate(-1)
	ui.release_all()
	_configure_vehicles()
	_stage_car()
	_orbit(1.0)

func _stage_car() -> void:
	player.reset(95.0,1.84)
	player.pose(course,1.0,-0.44)

func _command(id: String) -> void:
	ui.release_all()
	match id:
		"start":
			_begin_tutorial()
		"garage":
			mode = "garage"
		"back":
			_show_menu()
		"pause":
			player.hold_driving(true)
			paused = true
		"resume":
			player.hold_driving(false)
			paused = false
		"retry":
			paused = false
			if mode == "race":
				_begin_race()
			else:
				_reset_checkpoint("已重置检查点")
		"skip":
			_film_finished(StringName(film_id))
		"race":
			if completed:
				_begin_race()
		_:
			if id.begins_with("vehicle_"):
				selected = clampi(id.get_slice("_",1).to_int(),0,Car.DATA.size()-1)
				_save()
				_configure_vehicles()
				_stage_car()
				_orbit(1.0)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_ESCAPE:
			if mode in ["play","race"]:
				_command("resume" if paused else "pause")
			elif mode == "film":
				_command("skip")
			elif mode != "menu":
				_command("back")
		KEY_ENTER:
			if mode == "menu":
				_command("start")
			elif mode == "results":
				_command("race")
			elif mode == "film":
				_command("skip")
		KEY_R:
			if mode in ["play","race"]:
				_command("retry")
		KEY_LEFT, KEY_RIGHT:
			if mode == "garage":
				_command("vehicle_%d" % posmod(selected+(-1 if event.physical_keycode == KEY_LEFT else 1),Car.DATA.size()))

func _key(code: Key) -> bool:
	return Input.is_physical_key_pressed(code)

func _input_status() -> Array:
	var gas := 1.0 if ui.active("gas") or _key(KEY_W) or _key(KEY_UP) else 0.0
	var brake := 1.0 if ui.active("brake") or _key(KEY_S) or _key(KEY_DOWN) else 0.0
	var left := ui.active("left") or _key(KEY_A) or _key(KEY_LEFT)
	var right := ui.active("right") or _key(KEY_D) or _key(KEY_RIGHT)
	var turn := float(right) - float(left)
	return [gas,brake,turn,ui.active("drift") or _key(KEY_SPACE),ui.active("nitro") or _key(KEY_SHIFT)]

func _begin_tutorial() -> void:
	_configure_vehicles()
	fx.clear()
	stage = 0
	integrity = 100.0
	stage_start = start_at
	player.nitro = 0.82
	toast = ""
	player.reset(36.0,1.95)
	_start_film("opening")

func _track(animation: Animation, property: String, values: Array) -> void:
	var idx := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(idx, NodePath(".:%s" % property))
	animation.track_set_interpolation_type(idx,Animation.INTERPOLATION_LINEAR)
	for key in values:
		animation.track_insert_key(idx,key[0],key[1],key[2] if key.size() > 2 else 1.0)

func _start_film(id: String) -> void:
	player.end_driving()
	mode = "film"
	film_id = id
	film_clock = 0
	film_snapped = false
	shot_number = -1
	toast = ""
	ui.release_all()
	friend.show()
	course.show_gate(-1)
	var sequence := Animation.new()
	var library := AnimationLibrary.new()
	if animator.has_animation_library(""):
		animator.remove_animation_library("")
	match id:
		"opening":
			film_title = "序章　去湾汐市"
			sequence.length = 12.0
			_track(sequence,"film_lead",[[0.0,33.0],[2.7,35.0,2.0],[6.2,66.0],[12.0,145.0]])
			_track(sequence,"film_friend",[[0.0,40.0],[2.3,49.0],[6.2,86.0],[12.0,171.0]])
		"ambush":
			film_title = "北脊山口"
			sequence.length = 7.1
			film_begin = player.distance
			_track(sequence,"film_lead",[[0.0,film_begin],[7.1,film_begin+128.0]])
			_track(sequence,"film_friend",[[0.0,film_begin+23.0],[7.1,film_begin+167.0]])
			_track(sequence,"film_police",[[0.0,film_begin-25.0],[2.3,film_begin+25.0],[7.1,film_begin+113.0]])
			_track(sequence,"film_police_offset",[[0.0,8.1],[1.7,7.2],[4.1,4.2],[7.1,3.6]])
		_:
			film_title = "湾汐市　·　第七码头"
			sequence.length = 9.2
			film_begin = player.distance
			_track(sequence,"film_lead",[[0.0,film_begin],[3.9,film_begin+65.0],[7.0,film_begin+83.0],[9.2,film_begin+84.0]])
			_track(sequence,"film_friend",[[0.0,film_begin+22.0],[4.1,film_begin+71.0],[7.0,film_begin+88.0],[9.2,film_begin+88.6]])
	_track(sequence,"film_clock",[[0.0,0.0],[sequence.length,sequence.length]])
	_track(sequence,"film_bars",[[0.0,0.10],[0.43,1.0],[sequence.length-0.45,1.0],[sequence.length,0.3]])
	library.add_animation(StringName(id),sequence)
	animator.add_animation_library("",library)
	animator.play(id)
	animator.advance(0.0)
	_update_film(0.1)

func _film_finished(animation_name: StringName) -> void:
	if mode != "film" or String(animation_name) != film_id:
		return
	var clip := animator.get_animation(animation_name)
	if clip and animator.current_animation == film_id and animator.current_animation_position < clip.length - 0.05:
		animator.seek(clip.length,true)
	_update_film(0.1)
	animator.stop()
	match film_id:
		"opening":
			mode = "play"
			stage_start = 145
			player.reset(stage_start,1.65,15.0)
			_enter_stage(0)
		"ambush":
			mode = "play"
			stage_start = film_begin+128.0
			player.reset(stage_start,1.32,21.0)
			_enter_stage(4)
		_:
			mode = "results"
			completed = true
			race_finished = false
			result_title = "抵达湾汐市"
			result_subtitle = "序章完成　·　港区冲刺现已开放"
			result_detail = "林澈在第七码头等你发车。"
			_save()
	camera_shake = 0.0

func _update_film(delta: float) -> void:
	var t := film_clock
	var last_d: float = player.distance
	player.distance = film_lead
	player.speed = clampf(absf(film_lead-last_d)/maxf(delta,0.012),0,38)
	player.offset = 1.65 + (0.37*sin(t*0.50) if film_id == "opening" else 0.0)
	player.pose(course,delta)
	friend.speed = clampf(absf(film_friend-friend.distance)/maxf(delta,0.012),0,38)
	friend.distance = film_friend
	friend.offset = -1.7 + sin(t*0.65)*0.38
	friend.pose(course,delta)
	var p: Vector3 = player.position
	var side: Vector3 = course.right(player.distance)
	var fwd: Vector3 = course.forward(player.distance)
	var origin := p + Vector3.UP * 2.5
	var focus := p
	var shot := 0
	match film_id:
		"opening":
			police.hide()
			if t < 3.0:
				origin = p - fwd*(8.4-t*0.8) - side*(4.1+t*0.66) + Vector3.UP*(0.92+t*0.19)
				focus = p+fwd*3.7+Vector3.UP*0.84
				_dialogue("林澈","湾汐市六号匝道封路。走北脊，赶得上第七码头的发车。")
			elif t < 7.35:
				shot = 1
				origin = friend.position + fwd*(5.0-t*0.22) +side*4.55 + Vector3.UP*1.28
				focus = (p+friend.position)*0.5 +fwd*4.9+Vector3.UP*0.76
				_dialogue("周岑","车刚换完胎。你带路，我在出城匝道试试抓地。")
			else:
				shot = 2
				origin = p - fwd*9.8 +side*lerpf(-5.7,0.0,smoothstep(7.35,12.0,t))+Vector3.UP*lerpf(1.57,3.05,smoothstep(7.35,12.0,t))
				focus = p+fwd*9.0+Vector3.UP*0.72
				_dialogue("林澈","好。我把路线发给你，跟着路肩信标走。")
		"ambush":
			police.show()
			police.distance = film_police
			police.offset = film_police_offset
			police.speed = 24
			police.pose(course,delta,0.32*(1.0-smoothstep(1.0,4.7,t)))
			police.siren(t)
			if t < 3.05:
				origin = police.position + fwd*4.7+side*3.6+Vector3.UP*0.82
				focus = police.position-fwd*3.7+Vector3.UP*0.40
				_dialogue("林澈","有车从山口冲出来了。看后视镜，巡防队。")
			else:
				shot = 1
				origin = p-fwd*9.9+side*lerpf(-4.7,-0.25,smoothstep(3.0,7.0,t))+Vector3.UP*lerpf(1.25,2.95,smoothstep(3.0,7.0,t))
				focus = p+fwd*4.8+Vector3.UP*0.65
				_dialogue("周岑","他在往我这边并线。你先去码头，我来断后。")
			threat_level = 0.71
		_:
			police.hide()
			threat_level = 0
			if t < 4.2:
				origin = p+side*8.3+fwd*3.6+Vector3.UP*0.91
				focus = (p+friend.position)*0.5 +Vector3.UP*0.86
				_dialogue("林澈","追击信号消失了。看见吊机了吗？我们到了。")
			else:
				shot = 1
				origin = p-fwd*9.0+side*6.7+Vector3.UP*(3.5+(t-4.2)*0.85)
				focus = p+fwd*8.2+Vector3.UP*0.86
				_dialogue("周岑","到了。下一段计时，终点等我。")
	if shot != shot_number:
		shot_number = shot
		_shot(origin,focus,57.0,1.0)
	else:
		_shot(origin,focus,59.0,clampf(delta*8.0,0,1))

func _dialogue(speaker: String, caption: String) -> void:
	film_speaker = speaker
	film_caption = caption

func _enter_stage(index: int) -> void:
	stage = index
	stage_clock = 0
	skill_time = 0
	pass_ready = index in [3,7]
	pursuit_elapsed = -1
	boost_escape = 0
	destroyed = false
	crash_time = 0
	threat_level = 0.0
	threat_side = -1.0 if index == 5 else 1.0
	police.hide()
	course.show_gate(stage)
	objective_title = STAGES[stage][0]
	objective_hint = STAGES[stage][1]
	objective_secondary = STAGES[stage][2]
	objective_step = "%02d / %02d"%[index+1,STAGES.size()]
	if index in [4,5,6]:
		police.show()
		police.reset(maxf(0.0,stage_start-22.0),threat_side*3.4,player.speed)
		police.pose(course,0.03)
	if index == 5:
		player.nitro = maxf(0.78,player.nitro)
	if index == 7:
		_show_toast("已摆脱追击 · 跟随林澈",3.3)

func _show_toast(message: String, time: float = 2.3) -> void:
	toast = message
	toast_timer = time

func _drive_tutorial(delta: float, control: Array) -> void:
	stage_clock += delta
	var speed_limit: float = [34.0,31.0,60.0,42.0,37.0,45.0,38.0,60.0][stage]
	player.engine_limit = speed_limit
	player.drive(course,control[0],control[1],control[2],control[3],control[4],delta)
	if player.off_course:
		_reset_checkpoint("已重置检查点")
		return
	if stage <= 2 and not pass_ready:
		match stage:
			0:
				if player.speed > 7.0 and absf(control[2]) > 0.2 and control[2]*course.turn_rate(player.distance) < -0.00065:
					skill_time += delta
			1:
				skill_time += delta * float(player.drift_amount > 0.55)
			2:
				skill_time += delta * float(player.boosting)
		if skill_time >= [0.56,0.84,1.0][stage]:
			_confirm_skill()
	if stage in [4,5,6]:
		_pursuit(delta,control)
	if stage in [3,7] or stage < 3:
		var target := minf(goals[stage]+22.0,player.distance+27.0)
		friend.show()
		friend.distance = move_toward(friend.distance,target,delta*maxf(15.0,player.speed*1.22))
		friend.offset = -1.68 + 0.36*sin(elapsed*1.13)
		friend.speed = player.speed
		friend.pose(course,delta)
	else:
		friend.hide()
	if player.distance >= goals[stage]:
		if absf(player.offset) > course.WIDTH:
			_reset_checkpoint("已重置检查点")
			return
		if not pass_ready:
			_reset_checkpoint("动作尚未完成，从本段信标前重试")
			return
		sounds.gate.play()
		if stage == 3:
			_start_film("ambush")
		elif stage == STAGES.size()-1:
			_start_film("arrival")
		else:
			stage_start = goals[stage] + 1.5
			_enter_stage(stage+1)

func _confirm_skill() -> void:
	if pass_ready:
		return
	pass_ready = true
	objective_secondary = "动作确认 · 驶过前方信标"
	_show_toast("动作确认",1.55)
	sounds.gate.play()

func _pursuit(delta: float, control: Array) -> void:
	if destroyed:
		crash_time += delta
		threat_level = move_toward(threat_level,0.0,delta*1.6)
		police.speed = move_toward(police.speed,0.0,delta*26)
		police.distance = minf(course.total,police.distance+police.speed*delta)
		police.offset = move_toward(police.offset,threat_side*7.5,delta*4.1)
		police.pose(course,delta,threat_side*clampf(crash_time*2.5,0,2.72),threat_side*sin(crash_time*4)*0.38*maxf(0.0,1.0-crash_time*0.55))
		if crash_time > 2.45:
			police.hide()
		return
	if pass_ready:
		threat_level = move_toward(threat_level,0.27,delta)
		police.distance = maxf(stage_start-26.0,player.distance-13.5-stage_clock*0.88)
		police.offset = move_toward(police.offset,threat_side*3.6,3.0*delta)
		police.pose(course,delta)
		police.siren(elapsed)
		return
	threat_level = move_toward(threat_level,0.57,delta*2.0)
	if pursuit_elapsed < 0 and player.distance > stage_start+25.0 and player.speed > 10.6:
		pursuit_elapsed = 0.0
		threat_side = -1.0 if player.offset > 2.8 else (1.0 if player.offset < -2.8 else threat_side)
		threat_start_offset = player.offset
		threat_target = player.offset
		boost_escape = 0.0
		var side_word := "右侧" if threat_side > 0 else "左侧"
		var escape_word := "向左漂移" if threat_side > 0 else "向右漂移"
		match stage:
			4:
				_show_toast("%s车辆逼近 · %s" % [side_word,escape_word],2.8)
			5:
				_show_toast("%s车辆逼近 · 按住氮气" % side_word,2.8)
			6:
				_show_toast("%s追击车并排 · 向警车转向" % side_word,3.2)
		objective_secondary = "追击车在%s" % side_word
	if pursuit_elapsed < 0:
		police.distance = maxf(0.0,player.distance-16.5)
		police.offset = threat_side*3.3
	else:
		pursuit_elapsed += delta
		var t := pursuit_elapsed
		threat_level = lerpf(0.78,1.0,smoothstep(0.6,1.4,t))
		if stage == 6:
			var alongside := smoothstep(0.04,1.12,t)
			pursuit_gap = lerpf(-17.0,0.38,alongside)
			var target := clampf(threat_target+threat_side*2.52,-5.75,5.75)
			police.offset = move_toward(police.offset,target,delta*4.5)
			if absf(pursuit_gap) < 2.7 and absf(player.offset-police.offset) < 2.08 and control[2]*threat_side > 0.15 and player.speed > 12.0:
				destroyed = true
				player.receive_impact(course,threat_side,false)
				_confirm_skill()
				_show_toast("追击车已失去行动能力",2.8)
				fx.burst(police.position+Vector3.UP*0.55,course.forward(player.distance))
				sounds.impact.play()
				camera_shake = 1.0
			elif t > 5.25:
				pursuit_elapsed = -1
		else:
			if stage == 5 and player.boosting:
				boost_escape += delta
			var approach := smoothstep(0.05,1.72,t)
			var boost_gap := boost_escape*6.6
			pursuit_gap = lerpf(-16.8,0.54,approach)-boost_gap
			var closing := smoothstep(0.78,1.80,t)
			police.offset = lerpf(clampf(threat_target+threat_side*3.1,-6.5,6.5),threat_target,closing)
			if stage == 4 and t > 0.56 and player.drift_amount > 0.47 and (player.offset-threat_start_offset)*threat_side < -1.08:
				_confirm_skill()
				_show_toast("已漂移闪避",2.2)
			elif stage == 5 and t > 0.75 and boost_escape > 0.65 and pursuit_gap < -4.1:
				_confirm_skill()
				_show_toast("已用氮气拉开距离",2.2)
			elif t > 1.92:
				if absf(player.offset-police.offset) < 2.0 and absf(pursuit_gap) < 3.6:
					integrity -= 26
					player.receive_impact(course,threat_side,true)
					camera_shake = 1.0
					sounds.impact.play()
					fx.burst(player.position+Vector3.UP*0.55,course.forward(player.distance))
					if integrity <= 0.0:
						_reset_checkpoint("车辆受损 · 从本段重新发车")
						return
				pursuit_elapsed = -1
		police.distance = clampf(player.distance+pursuit_gap,0,course.total)
	police.speed = player.speed
	police.pose(course,delta, -threat_side*0.08 * float(threat_level > 0.7 and stage != 6))
	police.siren(elapsed)

func _reset_checkpoint(message: String) -> void:
	fx.clear()
	integrity = 100.0
	player.reset(stage_start,1.15,17.0)
	player.nitro = 0.89
	player.pose(course,0.2)
	friend.reset(stage_start+22.0,-1.9,17.0)
	friend.pose(course,0.2)
	_enter_stage(stage)
	_show_toast(message)
	_follow(1.0)

func _begin_race() -> void:
	_configure_vehicles()
	ui.release_all()
	fx.clear()
	mode = "race"
	paused = false
	race_finished = false
	stage = 0
	race_clock = 0
	race_start_count = 3.15
	threat_level = 0.0
	player.nitro = 0.85
	player.reset(course.marks[21]+10.0,1.65)
	friend.reset(player.distance-1.25,-1.85)
	friend.show()
	player.pose(course,0.2)
	friend.pose(course,0.2)
	_race_objective()
	_follow(1.0)

func _race_objective() -> void:
	objective_title = "港区冲刺"
	objective_hint = "与林澈同场，依次通过四个信标。"
	objective_step = "%02d / 04" % (stage+1)
	objective_secondary = "经过终点决定名次"
	course.show_gate(goals.size()+stage)

func _drive_race(delta: float, control: Array) -> void:
	if race_start_count > 0.0:
		race_start_count -= delta
		var number := ceili(race_start_count)
		_show_toast("发车" if number <= 0 else "%d  ·  准备发车" % number,0.42)
		return
	race_clock += delta
	player.engine_limit = 68.5
	player.drive(course,control[0],control[1],control[2],control[3],control[4],delta)
	if player.off_course or (player.distance >= race_goals[stage] and absf(player.offset) > course.WIDTH):
		var checkpoint: float = course.marks[21]+10.0 if stage == 0 else race_goals[stage-1]+1.0
		player.reset(checkpoint,1.65)
		player.pose(course,0.2)
		_show_toast("已重置检查点")
		return
	friend.speed = minf(friend.speed+delta*6.6,49.0+3.6*sin(race_clock*0.38))
	friend.distance = minf(race_goals[-1]+33.0,friend.distance+friend.speed*delta)
	friend.offset = -1.9+0.84*sin(race_clock*0.51)
	friend.pose(course,delta)
	objective_secondary = "%06.2f 秒  ·  %s" % [race_clock,"领先" if player.distance >= friend.distance else "追赶林澈"]
	if player.distance < race_goals[stage]:
		return
	stage += 1
	sounds.gate.play()
	if stage < race_goals.size():
		_race_objective()
		return
	race_finished = true
	player.end_driving()
	mode = "results"
	course.show_gate(-1)
	var victory: bool = friend.distance <= race_goals[-1]
	var is_best := best_seconds == 0.0 or race_clock < best_seconds
	if is_best:
		best_seconds = race_clock
	result_title = "冲刺完成"
	result_subtitle = "%s　·　%.2f 秒" % ["第 1 名" if victory else "第 2 名",race_clock]
	result_detail = "个人最佳 %.2f 秒%s" % [best_seconds,"　·　新纪录" if is_best else ""]
	_save()
	_follow(1.0)

func _shot(eye: Vector3, target: Vector3, fov: float, weight: float) -> void:
	if eye.distance_squared_to(target) < 0.018:
		return
	var goal := Transform3D(Basis.looking_at((target-eye).normalized(),Vector3.UP),eye)
	camera.global_transform = camera.global_transform.interpolate_with(goal,weight)
	camera.fov = lerpf(camera.fov,fov,weight)
	dome.global_position = camera.global_position

func _follow(weight: float) -> void:
	var p: Vector3 = player.position
	var speed: float = player.speed
	var fwd: Vector3 = course.forward(player.distance)
	var side: Vector3 = course.right(player.distance)
	var look_dir := Vector3(fwd.x,0.0,fwd.z).normalized()
	var behind := 6.95+speed*0.036
	var eye := p-look_dir*behind+Vector3.UP*(2.47+speed*0.026)
	eye += side*(-player.slip*0.28 + sin(elapsed*37.0)*camera_shake*0.19)
	eye.y = maxf(eye.y,course.center(player.distance-behind).y+1.9)
	var look := p + look_dir*(5.6+speed*0.072)+Vector3.UP*0.72
	_shot(eye,look,62.5+speed*0.15+(7.5 if player.boosting else 0.0),weight)

func _orbit(weight: float) -> void:
	var p: Vector3 = player.position
	var side: Vector3 = course.right(player.distance)
	var fwd: Vector3 = course.forward(player.distance)
	var phase := sin(elapsed*0.25)
	var origin := p + side*(5.7+phase*0.66) + fwd*(4.20+phase*0.76) + Vector3.UP*1.65
	var look := p+Vector3.UP*0.67
	var displacement := -2.02 if mode == "menu" else -1.45
	var lateral := (look-origin).normalized().cross(Vector3.UP)*displacement
	_shot(origin+lateral,look+lateral,57.5,weight)

func _physics_process(delta: float) -> void:
	elapsed += delta
	if not is_instance_valid(player):
		return
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast = ""
	if not paused:
		match mode:
			"play","race":
				var control := _test_controls() if flow_test else _input_status()
				if mode == "play":
					_drive_tutorial(delta,control)
				else:
					_drive_race(delta,control)
				if mode in ["play","race"]:
					camera_shake = move_toward(camera_shake,0,delta*2.5)
					if player.barrier_hit > 0.0 and not impact_previous:
						sounds.impact.play()
						fx.burst(player.position+Vector3.UP*0.35,course.forward(player.distance))
						camera_shake = 0.67
					impact_previous = player.barrier_hit > 0
					fx.during_drive(player,delta)
					course.pulse_gate(stage+(goals.size() if mode == "race" else 0),elapsed)
					_follow(1.0-exp(-delta*7.8))
			"film":
				_update_film(delta)
			"menu","garage":
				_orbit(1.0-exp(-delta*5.0))
	_sound_update(delta)
	if flow_test:
		_test_progress()

var flow_test := false
var flow_state := -1
var flow_last_stage := -1
var flow_time := 0.0

func _begin_flow_test() -> void:
	flow_test = true
	flow_state = 0
	_begin_tutorial()

func _test_controls() -> Array:
	# Test driver supplies the same inputs available to a player.
	var target_lane := 1.35
	var target_speed := 26.0
	var drift := false
	var boost := false
	if mode == "race":
		target_speed = 37.0
		boost = player.speed > 15.0
	elif stage == 0:
		target_speed = 23.0
	elif stage == 1 and not pass_ready:
		target_speed = 21.0
		var curve_direction := -signf(course.turn_rate(player.distance+7.0))
		if curve_direction != 0.0:
			target_lane = curve_direction*3.7
			drift = player.speed > 13.0
	elif stage == 2 and not pass_ready:
		boost = player.speed > 14.0
	elif stage in [4,5,6] and not pass_ready and pursuit_elapsed >= 0.0:
		match stage:
			4:
				target_lane = clampf(threat_start_offset-threat_side*3.2,-4.1,4.1)
				drift = true
			5:
				boost = true
			6:
				target_lane = threat_target if pursuit_elapsed < 0.46 else clampf(threat_target+threat_side*2.45,-4.8,4.8)
	var speed_mps: float = player.speed
	var target: Vector3 = course.point(player.distance+clampf(speed_mps*0.43,6.0,16.0),target_lane)
	var bearing: Vector3 = (target-player.global_position).normalized()
	var error := atan2(bearing.dot(player.global_basis.x),bearing.dot(-player.global_basis.z))
	var yaw_rate: float = player.rig.angular_velocity.y if player.driving else 0.0
	var turn := clampf(error*(3.8+speed_mps*0.085)+yaw_rate*0.24,-1.0,1.0)
	var throttle := clampf((target_speed-speed_mps)*0.14+0.44,0.0,1.0)
	var brake := clampf((speed_mps-target_speed-1.9)*0.12,0.0,1.0)
	if boost:
		throttle = 1.0
		brake = 0.0
	return [throttle,brake,turn,drift,boost]

func _test_progress() -> void:
	flow_time += get_physics_process_delta_time()
	if mode == "play" and stage != flow_last_stage:
		flow_last_stage = stage
		print("FLOW stage ",stage," d=",snappedf(player.distance,0.1))
	if mode == "results":
		if flow_state == 0:
			print("FLOW tutorial complete: ",completed)
			flow_state = 1
			_begin_race()
		else:
			print("FLOW sprint complete: ",result_subtitle)
			get_tree().quit(0)
	elif flow_time > 350.0:
		printerr("FLOW timeout mode=",mode," stage=",stage," pos=",player.distance," pass=",pass_ready," time=",skill_time," chase=",pursuit_elapsed)
		get_tree().quit(2)
