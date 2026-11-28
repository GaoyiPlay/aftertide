extends Control

signal command(id: String)
const PAPER := Color("#ebe9de")
const MUTED := Color("#afbec0")
const TEAL := Color("#78ddd2")
const CORAL := Color("#ff886e")
const DARK := Color("#101a21")
const CJK = preload("res://assets/ui-cjk.otf")
const LATIN = preload("res://assets/display.ttf")

var game
var phase := 0.0
var transition := 1.0
var previous_mode := ""
var pressed: Dictionary = {}
var steering_fingers: Dictionary = {}
var pulse: Dictionary = {}
var clickable: Array[Dictionary] = []
var frame_size := Vector2(1280,720)
var gutter := Vector2(28,24)
var control_glass: GradientTexture2D
var toast_glass := StyleBoxFlat.new()

func _ready() -> void:
	control_glass = _make_glass()
	toast_glass.bg_color = Color(0.055,0.09,0.12,0.66)
	toast_glass.set_corner_radius_all(15)

func _process(delta: float) -> void:
	phase += delta
	if game != null and previous_mode != game.mode:
		previous_mode = game.mode
		transition = 1.0
	transition = move_toward(transition,0.0,delta*3.8)
	for key in pulse:
		pulse[key] = move_toward(float(pulse[key]),1.0 if active(key) else 0.0,delta*9.0)
	queue_redraw()

func active(action: String) -> bool:
	return pressed.values().has(action)

func release_all() -> void:
	pressed.clear()
	steering_fingers.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_all()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		_pointer(touch.index,touch.position,touch.pressed)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if steering_fingers.has(drag.index):
			pressed.erase(drag.index)
			for item in clickable:
				if item.id in ["left","right"] and _hit_test(item,drag.position):
					pressed[drag.index] = item.id
					break
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pointer(-1,event.position,event.pressed)

func _hit_test(item: Dictionary, at: Vector2) -> bool:
	var area: Rect2 = item.area
	if item.get("circle",false):
		return area.get_center().distance_squared_to(at) <= pow(area.size.x*0.5 + 2.0,2.0)
	return area.has_point(at)

func _pointer(index: int, location: Vector2, down: bool) -> void:
	if not down:
		pressed.erase(index)
		steering_fingers.erase(index)
		return
	for item in clickable:
		if _hit_test(item,location):
			var id: String = item.id
			# A command may replace this scene immediately. Consume the event first.
			get_viewport().set_input_as_handled()
			if item.hold:
				pressed[index] = id
				pulse[id] = 0.20
				if id in ["left","right"]:
					steering_fingers[index] = true
			else:
				command.emit(id)
			return

func _draw() -> void:
	if game == null:
		return
	frame_size = size
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if OS.has_feature("mobile") and safe.size.x > 0:
		var screen := DisplayServer.screen_get_size()
		gutter.x = maxf(26.0, maxf(safe.position.x, screen.x-safe.end.x) * size.x / maxf(1.0, screen.x) + 14)
		gutter.y = maxf(22.0, maxf(safe.position.y, screen.y-safe.end.y) * size.y / maxf(1.0, screen.y) + 8)
	clickable.clear()
	match game.mode:
		"menu":
			_menu()
		"garage":
			_garage()
		"film":
			_cinematic()
		"play", "race", "sandbox":
			_driving()
			if game.paused:
				_paused()
		"results":
			_results()
	if transition > 0.0:
		draw_rect(Rect2(Vector2.ZERO,frame_size),Color(DARK,transition*transition*0.68))

func _panel(rect: Rect2, color: Color, bevel: float = 0.0) -> void:
	if bevel <= 0.0:
		draw_rect(rect,color)
		return
	var p := rect.position
	var e := rect.end
	draw_colored_polygon(PackedVector2Array([p,Vector2(e.x-bevel,p.y),Vector2(e.x,p.y+bevel),e,Vector2(p.x+bevel,e.y),Vector2(p.x,e.y-bevel)]),color)

func _text(line: String, at: Vector2, pixels: int, color: Color = PAPER, font: Font = CJK, alignment: int = 0) -> void:
	var text_width := font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	var origin := at
	origin.x -= text_width*(0.5 if alignment == 1 else (1.0 if alignment == 2 else 0.0))
	draw_string(font,origin,line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,color)

func _bar(rect: Rect2, amount: float, color: Color) -> void:
	draw_rect(rect,Color(0.61,0.72,0.73,0.19))
	if amount > 0.0:
		draw_rect(Rect2(rect.position,Vector2(rect.size.x*clampf(amount,0,1),rect.size.y)),color)

func _button(id: String, label: String, at: Rect2, primary: bool = false, hold: bool = false, hint: String = "", locked: bool = false) -> void:
	if OS.has_feature("mobile"):
		hint = ""
	var power: float = pulse.get(id,0.0)
	var hover := not OS.has_feature("mobile") and at.has_point(get_local_mouse_position())
	var mat := TEAL if primary else Color(0.045,0.078,0.102,0.78 if hold else 0.94)
	if locked:
		mat = Color(0.067,0.095,0.114,0.76)
	if power > 0.0 or hover:
		mat = mat.lerp(CORAL, minf(power*0.56+float(hover)*0.13,0.67))
	var visual := at.grow(-power*2.8)
	_panel(visual,mat,9.0)
	var ink := DARK if primary and not locked else (MUTED if locked else PAPER)
	draw_line(visual.position+Vector2(11,2),visual.position+Vector2(visual.size.x-15,2),ink.darkened(0.22) if primary else Color(TEAL,0.36+power*0.57),1.2,true)
	var center := visual.get_center()
	var start := center.y+7 if hint.is_empty() else center.y+1
	_text(label,Vector2(center.x,start),22,ink,CJK,1)
	if not hint.is_empty():
		_text(hint,Vector2(center.x,center.y+19),12,ink if active(id) else (DARK if primary else MUTED),LATIN,1)
	if not locked:
		clickable.append({"id":id,"area":at,"hold":hold})

func _scrim(rect: Rect2, horizontal: bool, start: Color, end: Color) -> void:
	var p := rect.position
	var e := rect.end
	var coords := PackedVector2Array([p,Vector2(e.x,p.y),e,Vector2(p.x,e.y)])
	var shades := PackedColorArray([start,end,end,start] if horizontal else [start,start,end,end])
	draw_polygon(coords,shades)

func _fan_notice(at: Vector2) -> void:
	_text("非官方《极品飞车》同人项目，与 NFS 官方游戏及其世界观无关。",at,14,Color("#c6c8bf"))

func _menu() -> void:
	_scrim(Rect2(Vector2.ZERO,Vector2(frame_size.x*0.60,frame_size.y)),true,Color(0.042,0.075,0.098,0.97),Color(0.045,0.092,0.12,0.0))
	_scrim(Rect2(Vector2(0,frame_size.y-235),Vector2(frame_size.x,235)),false,Color(0.03,0.049,0.061,0),Color(0.026,0.041,0.057,0.93))
	var x := gutter.x+38
	var y := maxf(gutter.y+60,frame_size.y*0.18)
	draw_line(Vector2(x,y-20),Vector2(x+30,y-20),CORAL,4.5,true)
	_text("AFTERTIDE",Vector2(x,y+71),76,PAPER,LATIN)
	_text("余潮公路",Vector2(x+2,y+137),58)
	_text("序章　去湾汐市",Vector2(x+4,y+184),23,MUTED)
	var row := frame_size.y - 214
	_button("start","出发",Rect2(x,row,277,58),true,false,"ENTER")
	_button("garage","车库",Rect2(x,row+70,128,49))
	if game.completed:
		_button("race","港区冲刺",Rect2(x+142,row+70,135,49))
	else:
		_button("race","港区冲刺",Rect2(x+142,row+70,135,49),false,false,"",true)
		_text("通关序章后解锁",Vector2(x+289,row+102),13,MUTED)
	_button("test_map","自由测试场",Rect2(x,row+131,277,43))
	_fan_notice(Vector2(x,frame_size.y-gutter.y-9))
	_text("BAYWATER",Vector2(frame_size.x-gutter.x-8,gutter.y+30),23,PAPER,LATIN,2)
	_text("LOCAL TIME  /  18:42",Vector2(frame_size.x-gutter.x-8,gutter.y+52),12,MUTED,LATIN,2)

func _garage() -> void:
	var x := gutter.x + 20
	_scrim(Rect2(Vector2.ZERO,Vector2(frame_size.x*0.57,frame_size.y)),true,Color(0.045,0.076,0.094,0.98),Color(0.045,0.076,0.094,0))
	_scrim(Rect2(Vector2(0,frame_size.y-170),Vector2(frame_size.x,170)),false,Color(0.035,0.06,0.08,0),Color(0.024,0.048,0.062,0.92))
	_text("车库",Vector2(x,gutter.y+51),48)
	for i in game.vehicle_data.size():
		var active_slot: bool = i == game.selected
		var spec: Array = game.vehicle_data[i]
		var area := Rect2(x,gutter.y+76+i*53,294,46)
		_panel(area,Color(TEAL,0.19) if active_slot else Color(DARK,0.82),7)
		draw_rect(Rect2(area.position+Vector2(0,6),Vector2(3,34)),TEAL if active_slot else Color(TEAL,0.22))
		_text("%02d" % (i+1),area.position+Vector2(17,29),15,TEAL if active_slot else MUTED,LATIN)
		_text(spec[0],area.position+Vector2(56,30),19,PAPER,LATIN)
		clickable.append({"id":"vehicle_%s"%i,"area":area,"hold":false})
	var s: Array = game.vehicle_data[game.selected]
	_text(s[0],Vector2(frame_size.x-gutter.x-12,frame_size.y-gutter.y-85),33,PAPER,LATIN,2)
	_text(s[2],Vector2(frame_size.x-gutter.x-12,frame_size.y-gutter.y-55),20,TEAL,CJK,2)
	_text("最高时速 %d km/h · 氮气额外加速" % roundi(s[4]*3.6),Vector2(frame_size.x-gutter.x-12,frame_size.y-gutter.y-24),15,MUTED,CJK,2)
	_button("back","返回主菜单",Rect2(x,frame_size.y-gutter.y-73,160,51))

func _cinematic() -> void:
	var bars := game.film_bars as float
	draw_rect(Rect2(0,0,frame_size.x,56*bars),Color("#0b1219"))
	draw_rect(Rect2(0,frame_size.y-76*bars,frame_size.x,76*bars),Color("#0b1219"))
	if not game.film_caption.is_empty():
		var overlay_w := minf(frame_size.x-90,890.0)
		_scrim(Rect2((frame_size.x-overlay_w)/2,frame_size.y-158,overlay_w,104),false,Color(DARK,0),Color(DARK,0.89))
		_text(game.film_speaker,Vector2(frame_size.x/2,frame_size.y-111),17,TEAL,CJK,1)
		_text(game.film_caption,Vector2(frame_size.x/2,frame_size.y-77),25,PAPER,CJK,1)
	_text(game.film_title,Vector2(gutter.x+15,maxf(29.0,gutter.y+12)),19,PAPER)
	_button("skip","跳过",Rect2(frame_size.x-gutter.x-96,gutter.y+60,92,38))

func _make_glass() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.52,0.86,0.98,1.0])
	gradient.colors = PackedColorArray([
		Color(0.16,0.23,0.30,0.76),
		Color(0.11,0.17,0.22,0.62),
		Color(0.10,0.18,0.24,0.54),
		Color(0.08,0.14,0.19,0.48),
		Color(0.08,0.14,0.19,0.0)])
	var texture := GradientTexture2D.new()
	texture.width = 192
	texture.height = 192
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5,0.5)
	texture.fill_to = Vector2(0.5,0.0)
	return texture

func _hud_text(line: String, at: Vector2, pixels: int, ink: Color = PAPER, font: Font = CJK, alignment: int = 1) -> void:
	var line_width := font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	var origin := at - Vector2(line_width * (0.5 if alignment == 1 else float(alignment == 2)),0)
	draw_string_outline(font,origin,line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,4,Color(0.025,0.045,0.06,0.90))
	draw_string(font,origin,line,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,ink)

func _pedal(id: String, label: String, center: Vector2, radius: float, tint: Color) -> void:
	var power: float = pulse.get(id,0.0)
	var is_pause := id == "pause"
	var hover := not OS.has_feature("mobile") and not is_pause and center.distance_to(get_local_mouse_position()) < radius
	var active_amount := maxf(power,0.13 if hover else 0.0)
	var size := radius * (1.0 - 0.070*power)
	var rect := Rect2(center-Vector2.ONE*size,Vector2.ONE*size*2.0)
	draw_circle(center+Vector2(0,3),size*0.97,Color(0.019,0.038,0.05,0.30),true,-1.0,true)
	draw_texture_rect(control_glass,rect,false)
	if active_amount > 0.0:
		draw_circle(center,size*0.970,Color(tint,active_amount*0.28),true,-1.0,true)
	var rim := PAPER.lerp(tint,0.45+active_amount*0.55)
	draw_arc(center,size-1.0,0.0,TAU,56,Color(rim,0.42+active_amount*0.47),1.35,true)
	draw_arc(center,size-4.0,PI*1.08,PI*1.94,32,Color(rim,0.28+active_amount*0.28),2.2,true)
	if id in ["gas","nitro"]:
		draw_arc(center,size-1.0,PI*0.19,PI*0.81,32,Color(tint,0.68+active_amount*0.30),2.3,true)
	var glyph_at := center if label.is_empty() else center - Vector2(0,size*0.14)
	_control_symbol(id,glyph_at,size*(0.80 if is_pause else 1.0),PAPER.lerp(tint,0.15+active_amount*0.85))
	if not label.is_empty():
		_hud_text(label,center+Vector2(0,size*0.56),roundi(clampf(size*0.27,15,19)),Color("#e1eef3"))
	clickable.append({"id":id,"area":Rect2(center-Vector2.ONE*radius,Vector2.ONE*radius*2.0),"hold":not is_pause,"circle":true})

func _control_symbol(id: String, center: Vector2, radius: float, ink: Color) -> void:
	var k := radius*0.015
	var stroke := 3.4*k
	match id:
		"left","right":
			var d := -1.0 if id == "left" else 1.0
			for i in [-1.0,1.0]:
				var pivot := center + Vector2(i*7.3*k,0.0)
				var shade := Color(ink,0.58) if signf(i) != d else ink
				draw_polyline(PackedVector2Array([pivot+Vector2(-d*6.9,-13)*k,pivot+Vector2(d*6.9,0)*k,
					pivot+Vector2(-d*6.9,13)*k]),shade,stroke*1.55,true)
		"gas":
			var shape := PackedVector2Array([Vector2(-8,-16),Vector2(10,-16),Vector2(7,15),Vector2(-12,15),Vector2(-8,-16)])
			for i in shape.size():
				shape[i] = center + shape[i]*k
			draw_polyline(shape,ink,stroke,true)
			for i in [-1,0,1]:
				var offset := Vector2(-i*0.4,i*5.2) * k
				draw_line(center+offset+Vector2(-5,0)*k,center+offset+Vector2(4,0)*k,ink,stroke*0.62,true)
		"brake":
			var shape := PackedVector2Array([Vector2(-16,-8),Vector2(16,-8),Vector2(14,10),
				Vector2(10,13),Vector2(-10,13),Vector2(-14,10),Vector2(-16,-8)])
			for i in shape.size():
				shape[i] = center + shape[i]*k
			draw_polyline(shape,ink,stroke,true)
			draw_line(center+Vector2(-8,1)*k,center+Vector2(8,1)*k,ink,stroke*0.80,true)
		"drift":
			var slide := PackedVector2Array([Vector2(-17,-3),Vector2(-12,-9),Vector2(-4,-10),
				Vector2(5,-6),Vector2(11,-6),Vector2(16,-10),Vector2(18,-12)])
			for i in slide.size():
				slide[i] = center + slide[i]*k
			draw_polyline(slide,ink,stroke,true)
			draw_polyline(PackedVector2Array([center+Vector2(-10,10)*k,center+Vector2(-3,4)*k,
				center+Vector2(4,4)*k,center+Vector2(10,7)*k,center+Vector2(17,5)*k]),Color(ink,0.65),stroke,true)
		"nitro":
			var spark := PackedVector2Array([Vector2(3,-20),Vector2(-12,3),Vector2(-1,3),Vector2(-5,19),
				Vector2(13,-6),Vector2(2,-6)])
			for i in spark.size():
				spark[i] = center + spark[i]*k
			draw_colored_polygon(spark,ink)
		"pause":
			for i in [-1.0,1.0]:
				var p := center + Vector2(i*5.0,0)*k
				draw_line(p-Vector2(0,11)*k,p+Vector2(0,11)*k,ink,5.1*k,true)

func _map(center: Vector2) -> void:
	var radius := 57.0
	draw_texture_rect(control_glass,Rect2(center-Vector2.ONE*radius,Vector2.ONE*radius*2.0),false)
	draw_arc(center,radius-1.0,0,TAU,56,Color(PAPER,0.52),1.3,true)
	if game.mode == "sandbox":
		for r in [17.0,34.0,49.0]:
			draw_arc(center,r,0,TAU,40,Color(TEAL,0.18),1.0,true)
		var car_position: Vector3 = game.player.global_position
		var dot := center + Vector2(car_position.x,car_position.z).limit_length(900.0)*0.052
		draw_circle(dot,3.5,TEAL,true,-1.0,true)
		return
	var route = game.course
	var car = game.player
	var planar_nose: Vector3 = -car.global_basis.z
	planar_nose.y = 0
	planar_nose = planar_nose.normalized()
	var right := planar_nose.cross(Vector3.UP)
	var anchor: Vector3 = car.global_position
	var samples := PackedVector2Array()
	for i in range(-8,21):
		var ahead: Vector3 = route.center(car.distance+float(i)*8.0)-anchor
		samples.append(center + Vector2(ahead.dot(right),-ahead.dot(planar_nose)).limit_length(152.0)*0.33)
	draw_polyline(samples,Color(DARK,0.62),6.0,true)
	draw_polyline(samples,Color(TEAL,0.91),2.9,true)
	var next_distance: float = game.race_goals[game.stage] if game.mode == "race" else game.goals[game.stage]
	var checkpoint: Vector3 = route.center(next_distance)-anchor
	var marker := center + Vector2(checkpoint.dot(right),-checkpoint.dot(planar_nose)).limit_length(150.0)*0.33
	draw_circle(marker,4.5,Color(DARK,0.92),true,-1,true)
	draw_circle(marker,3.4,TEAL,false,1.4,true)
	var arrow := PackedVector2Array([center+Vector2(0,-8),center+Vector2(6,6),center+Vector2(0,3),center+Vector2(-6,6)])
	draw_colored_polygon(arrow,PAPER)

func _driving() -> void:
	var w := frame_size.x
	var h := frame_size.y
	var right := w-gutter.x
	var top := gutter.y
	var bottom := h-gutter.y
	var mid := w*0.5
	var car = game.player
	var speed := car.speed as float
	var accent := TEAL.lerp(CORAL, game.threat_level as float)
	var scale_factor := clampf(minf((w-2.0*gutter.x)/1216.0,h/720.0),0.76,1.08)

	_scrim(Rect2(0,0,w,162),false,Color(DARK,0.54),Color(DARK,0))
	_scrim(Rect2(0,h-150,w,150),false,Color(DARK,0),Color(DARK,0.64))
	var map_center := Vector2(gutter.x+58,top+60)
	_map(map_center)
	var zone_name: String = "自由测试场 · 2 km × 2 km" if game.mode == "sandbox" else game.course.zone(car.distance)
	_hud_text(zone_name,Vector2(map_center.x,top+141),15,Color("#d3e2e7"))
	_pedal("pause","",Vector2(right-33,top+33),33.0,PAPER)

	var heading := Vector2(mid,top+30)
	_hud_text(game.objective_title,heading,29,PAPER)
	var topic_width := CJK.get_string_size(game.objective_title,HORIZONTAL_ALIGNMENT_LEFT,-1,29).x
	_hud_text(game.objective_step,heading+Vector2(topic_width*0.5+20,0),16,accent,LATIN,0)
	_hud_text(game.objective_hint,Vector2(mid,top+59),20,Color("#dce8eb"))
	_hud_text(game.objective_secondary,Vector2(mid,top+83),15,accent)
	if not game.toast.is_empty():
		var toast_at := Vector2(mid,top+125)
		var line_width := CJK.get_string_size(game.toast,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x
		var content_box := Rect2(toast_at-Vector2(line_width*0.5+21,22),Vector2(line_width+42,34))
		draw_style_box(toast_glass,content_box)
		_hud_text(game.toast,toast_at,19,accent)

	if game.mode == "sandbox":
		_button("next_car","切换车辆",Rect2(right-157,top+83,151,40))
		var slip_degrees := rad_to_deg(car.drift_angle)
		_hud_text("侧滑 %+.0f°   连续旋转 %.0f°" % [slip_degrees,game.best_drift_rotation],Vector2(mid,top+118),17,TEAL)
		_hud_text(car.DATA[car.slot][0],Vector2(map_center.x,top+167),13,PAPER,LATIN)
	var speed_anchor := Vector2(mid,bottom-39)
	_hud_text("%03d" % roundi(speed*3.6),speed_anchor,68,PAPER,LATIN)
	var gear := clampi(floori(speed/9.4)+1,1,6)
	var gear_label := "R" if car.reversing else "%d 挡" % gear
	_hud_text("km/h  ·  "+gear_label,speed_anchor+Vector2(0,20),16,Color("#d7e4e8"))
	_bar(Rect2(mid-105,bottom-6,210,4),car.nitro,accent if car.boosting else TEAL)
	if game.threat_level > 0.0:
		_hud_text("车况 %d%%" % roundi(game.integrity),speed_anchor-Vector2(0,80),15,CORAL)
		_bar(Rect2(mid-54,bottom-106,108,3),game.integrity/100.0,CORAL)

	var steering_radius := 70.0*scale_factor
	var steering_y := bottom-76.0*scale_factor
	_pedal("left","左转",Vector2(gutter.x+76.0*scale_factor,steering_y),steering_radius,PAPER)
	_pedal("right","右转",Vector2(gutter.x+230.0*scale_factor,steering_y),steering_radius,PAPER)
	_pedal("brake","刹车",Vector2(right-374.0*scale_factor,bottom-63.0*scale_factor),58.0*scale_factor,CORAL)
	_pedal("drift","漂移",Vector2(right-243.0*scale_factor,bottom-71.0*scale_factor),64.0*scale_factor,PAPER)
	_pedal("gas","油门",Vector2(right-85.0*scale_factor,bottom-86.0*scale_factor),82.0*scale_factor,TEAL)
	_pedal("nitro","氮气",Vector2(right-157.0*scale_factor,bottom-222.0*scale_factor),57.0*scale_factor,Color("#93caff"))
	if car.boosting or game.threat_level > 0.75:
		var shade := Color(TEAL,0.20) if car.boosting else Color(CORAL,0.18+sin(phase*10.0)*0.05)
		draw_line(Vector2(0,h*0.19),Vector2(0,h*0.83),shade,10)
		draw_line(Vector2(w,h*0.19),Vector2(w,h*0.83),shade,10)
	if car.boosting:
		for i in 9:
			var f := fposmod(phase*2.5+i*0.173,1.0)
			var p := Vector2(w*0.5,h*0.48)
			var ray := Vector2((1.0 if i % 2 == 0 else -1.0)*w*0.66,(0.11+i*0.042)*h)
			draw_line(p+ray*(0.67+f*0.35),p+ray*(0.68+f*0.44),Color(TEAL,(1.0-f)*0.28),1.8,true)

func _paused() -> void:
	clickable.clear()
	draw_rect(Rect2(Vector2.ZERO,frame_size),Color(DARK,0.84))
	var p := frame_size*0.5
	_panel(Rect2(p-Vector2(230,152),Vector2(460,305)),Color("#182831"),15)
	_text("已暂停",p-Vector2(0,91),37,PAPER,CJK,1)
	_button("resume","继续驾驶",Rect2(p.x-170,p.y-61,340,56),true)
	_button("retry","重置检查点",Rect2(p.x-170,p.y+7,340,49))
	_button("back","返回主菜单",Rect2(p.x-170,p.y+67,340,49))

func _results() -> void:
	_scrim(Rect2(Vector2.ZERO,frame_size),true,Color(DARK,0.96),Color(DARK,0.09))
	var x := gutter.x + 42
	var y := frame_size.y * 0.30
	_text(game.result_title,Vector2(x,y+45),50)
	_text(game.result_subtitle,Vector2(x+2,y+95),22,TEAL)
	_text(game.result_detail,Vector2(x+2,y+130),17,MUTED)
	var row := frame_size.y-gutter.y-112
	_button("race", "开始港区冲刺" if not game.race_finished else "再跑一次",Rect2(x,row,215,59),true)
	_button("back","返回主菜单",Rect2(x+232,row,173,59))
	_fan_notice(Vector2(x,frame_size.y-gutter.y))
