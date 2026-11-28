extends Node3D

# Drop scenes/player_platform.tscn onto any collision-layer-1 road surface.
# No course/timeline dependency. The host may instead drive it via collect_controls().
signal exit_requested
signal vehicle_changed(index: int)
@export_range(0,4) var vehicle_index := 0
@export var externally_driven := false
@export var speed_effects := true
@onready var player = $Vehicle
@onready var camera = $FollowCamera
@onready var ui = $HUD/Interface
@onready var fx = $Trails
@onready var speed_view: ColorRect = $SpeedEffects/PeripheralBlur
var mode := "sandbox"
var paused := false
var threat_level := 0.0
var toast := ""
var objective_title := "自由试驾"
var objective_hint := "松油门＋方向＋手刹入漂，补油维持，反打收尾。"
var objective_secondary := "自由控制漂移弧线 · 刹停后继续按刹车倒车"
var objective_step := ""
var spawn_point := Transform3D.IDENTITY
var effect_strength := 0.0
var best_drift_rotation := 0.0
var travel_distance := 0.0
var previous_position := Vector3.ZERO
var engine_audio := AudioStreamPlayer.new()
var turbine_audio := AudioStreamPlayer.new()

func _ready() -> void:
	fx.top_level = true
	fx.global_transform = Transform3D.IDENTITY
	camera.top_level = true
	camera.make_current()
	if externally_driven:
		engine_audio.free()
		turbine_audio.free()
	else:
		ui.game = self
		ui.command.connect(_command)
		set_vehicle(vehicle_index)
		spawn_point = global_transform
		spawn_point.origin += Vector3.UP*0.11
		respawn()
		_setup_audio()

func _setup_audio() -> void:
	for pair in [[engine_audio,"engine"],[turbine_audio,"turbine"]]:
		var audio := pair[0] as AudioStreamPlayer
		add_child(audio)
		if DisplayServer.get_name() != "headless":
			var stream := load("res://assets/%s.wav"%pair[1]).duplicate() as AudioStreamWAV
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = stream.data.size()/2
			audio.stream = stream
			audio.volume_db = -50.0
			audio.play()

func set_vehicle(index: int) -> void:
	vehicle_index = clampi(index,0,4)
	if is_instance_valid(player):
		player.end_driving()
		remove_child(player)
		player.queue_free()
	player = preload("res://scripts/vehicle.gd").new()
	player.name = "Vehicle"
	add_child(player)
	player.configure(vehicle_index,true)
	vehicle_changed.emit(vehicle_index)

func collect_controls() -> Array:
	var gas := float(ui.active("gas") or Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
	var brake := float(ui.active("brake") or Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
	var left: bool = ui.active("left") or Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
	var right: bool = ui.active("right") or Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
	return [gas,brake,float(right)-float(left),ui.active("drift") or Input.is_physical_key_pressed(KEY_SPACE),ui.active("nitro") or Input.is_physical_key_pressed(KEY_SHIFT)]

func respawn() -> void:
	ui.release_all()
	paused = false
	fx.clear()
	player.spawn_free(spawn_point)
	previous_position = player.global_position
	camera.follow(player,0.0,0.0,true)
	best_drift_rotation = 0.0

func _command(id: String) -> void:
	match id:
		"pause", "resume":
			ui.release_all()
			paused = id == "pause"
			player.hold_driving(paused)
		"retry":
			respawn()
		"back":
			ui.release_all()
			exit_requested.emit()
		"next_car":
			set_vehicle((vehicle_index+1)%5)
			respawn()

func _unhandled_key_input(event: InputEvent) -> void:
	if externally_driven or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_R:
			respawn()
		KEY_ESCAPE:
			_command("resume" if paused else "pause")
		KEY_TAB:
			_command("next_car")

func _physics_process(delta: float) -> void:
	if externally_driven:
		return
	if not paused:
		player.drive_free(collect_controls(),delta)
		fx.during_drive(player,delta)
		camera.follow(player,delta,player.barrier_hit)
		travel_distance += player.global_position.distance_to(previous_position)
		previous_position = player.global_position
		if player.drift_active:
			best_drift_rotation = maxf(best_drift_rotation,absf(rad_to_deg(player.rig.drift_rotation)))
		# Only recover below the world; no route constraint or invisible steering.
		if player.global_position.y < -20.0:
			respawn()
	engine_audio.pitch_scale = lerpf(engine_audio.pitch_scale,0.68+player.speed*0.042-floorf(player.speed/11.0)*0.20,minf(1.0,delta*8.0))
	engine_audio.volume_db = -44.0 if paused else -18.0
	turbine_audio.volume_db = -17.0 if player.boosting and not paused else -60.0
	update_speed_effect(delta,not paused)

func update_speed_effect(delta: float, driving: bool) -> void:
	var target := smoothstep(30.56,55.56,player.speed) if driving and speed_effects else 0.0
	if player.boosting and driving and speed_effects:
		target = minf(1.0,target+0.24)
	effect_strength = move_toward(effect_strength,target,delta*3.4)
	speed_view.visible = effect_strength>0.005
	(speed_view.material as ShaderMaterial).set_shader_parameter("strength",effect_strength)
