extends Node2D

@onready var player: CollisionShape2D = %Player
@onready var intersections: Area2D = %Intersections
@onready var expressionLabel: Label = %ExpressionLabel
@onready var bgDotted: Panel = %BgDotted
@onready var funcs: Panel = %Funcs

var main_theme: Theme = preload("res://themes/main.tres")
var custom_font: Font = preload("res://static/FeatureMono-Regular.ttf")

var center: Vector2
var radius: float
var targets: Array[Vector2] = []
var targets_hit: Array[bool] = []
var solution_path: PackedVector2Array = []
var type_hint = ""
var solution_hint = ""
var hint_step = 0

var speeds = [1, 2, 4, 8]
var speed_names = ["0.5x", "1x", "2x", "4x"]
var speed_idx = 1

var stop_rolling_player = false
var collided = false
var circles_created = false
var show_axes = false
var game_won = false
var is_firing = false

var colliders = []
var expr_len = []
var expression = ""
var current_line: Line2D = null

func create_phys_circle():
	if center.x - radius < 60 or center.x + radius > 1550 or center.y - radius < 130 or center.y + radius > 890:
		return false
	var body = StaticBody2D.new()
	var shape = CircleShape2D.new()
	shape.radius = radius
	var collider = CollisionShape2D.new()
	collider.shape = shape
	body.add_child(collider)
	body.global_position = center
	body.collision_layer = 1
	if is_spawn_free(shape, center):
		add_child(body)
		colliders.append([center, radius])
		return true
	return false

func is_spawn_free(shape: Shape2D, pos: Vector2):
	var space_state = get_world_2d().direct_space_state
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	params.collide_with_bodies = true
	params.collide_with_areas = true
	var parent: CharacterBody2D = player.get_parent()
	params.exclude = [parent.get_rid()]
	params.transform = Transform2D(0.0, pos)
	return space_state.intersect_shape(params).is_empty()

func _ready() -> void:
		# Прижимаем панель калькулятора строго к правому краю экрана
	var vp_size = get_viewport_rect().size
	funcs.position.x = vp_size.x - funcs.size.x - 16.0
	
	
	var top_bar = Control.new()
	top_bar.z_index = 10
	add_child(top_bar)

	_make_btn(top_bar, "<- Назад", Vector2(32, 28), Vector2(160, 56), func(): get_tree().change_scene_to_file("res://scenes/select.tscn"))
	_make_btn(top_bar, "Новая карта", Vector2(208, 28), Vector2(200, 56), func(): get_tree().reload_current_scene())
	_make_btn(top_bar, "Подсказка", Vector2(424, 28), Vector2(180, 56), _on_hint_pressed)

	var spd_btn = _make_btn(top_bar, "Скорость: 1x", Vector2(620, 28), Vector2(220, 56), func(): pass)
	spd_btn.pressed.connect(func():
		speed_idx = (speed_idx + 1) % speeds.size()
		spd_btn.text = "Скорость: " + speed_names[speed_idx]
	)

	var cb = find_child("CheckBox", true, false)
	if cb is CheckBox:
		cb.toggled.connect(func(pressed: bool): show_axes = pressed; queue_redraw())
		var row4 = funcs.find_child("Button row4", true, false)
		if row4 != null and row4.get_child_count() >= 2:
			var nroot_btn = row4.get_child(1)
			if nroot_btn is BaseButton:
				for conn in nroot_btn.pressed.get_connections():
					nroot_btn.pressed.disconnect(conn["callable"])
				nroot_btn.pressed.connect(func(): _append_token("x^(1/"))


	var pos = Vector2(randf_range(90, 200), randf_range(380, 620))
	player.get_parent().global_position = pos
	_generate_guaranteed_targets(pos)

	for t_idx in range(targets.size()):
		var prev_pt = pos if t_idx == 0 else targets[0]
		var mid = (prev_pt + targets[t_idx]) / 2.0
		for attempt in range(80):
			center = mid + Vector2(randf_range(-40.0, 40.0), randf_range(-45.0, 45.0))
			radius = randf_range(40.0, 65.0)
			if _is_circle_valid(center, radius, pos) and create_phys_circle():
				break

	for i in range(4):
		var created = false
		var attempts = 0
		while not created and attempts < 120:
			center = Vector2(randf_range(pos.x + 120.0, targets[1].x - 60.0), randf_range(160, 840))
			radius = randf_range(35.0, 75.0)
			if _is_circle_valid(center, radius, pos):
				created = create_phys_circle()
			attempts += 1
	circles_created = true

	stop_rolling_player = true
	queue_redraw()
	var r1 = funcs.get_global_rect()
	bgDotted.material.set_shader_parameter("hole", Vector4(r1.position.x, r1.position.y, r1.size.x, r1.size.y))

func _make_btn(parent: Node, txt: String, pos: Vector2, sz: Vector2, cb: Callable) -> Button:
	var b = Button.new()
	b.theme = main_theme
	b.text = txt
	b.add_theme_font_size_override("font_size", 22)
	b.position = pos
	b.size = sz
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _is_circle_valid(c_pos: Vector2, c_rad: float, p_pos: Vector2) -> bool:
	if c_pos.distance_to(p_pos) < c_rad + 50.0: return false
	for t in targets:
		if c_pos.distance_to(t) < c_rad + 45.0: return false
	for pt in solution_path:
		if c_pos.distance_to(pt) < c_rad + 14.0: return false
	return true

func _on_hint_pressed() -> void:
	if hint_step == 0:
		expressionLabel.text = "Подсказка (1/2): " + type_hint
		hint_step = 1
	else:
		expressionLabel.text = "Ответ (2/2): y = " + solution_hint

func _generate_guaranteed_targets(p_pos: Vector2) -> void:
	targets.clear()
	targets_hit.clear()
	hint_step = 0
	var fn: Callable
	while true:
		var kind = randi() % 4
		if kind == 0:
			var s = -1.0 if randf() < 0.5 else 1.0
			var b = s * [0.4, 0.5, 0.6][randi() % 3]
			var a = -s * [0.02, 0.025, 0.03][randi() % 3]
			type_hint = "дуга параболы вида b*x + a*x^2"
			solution_hint = "%s * x %s %s * x^2" % [str(b), ("-" if a < 0 else "+"), str(abs(a))]
			fn = func(x): return b * x + a * x * x
		elif kind == 1:
			var amp = [-2.5, -2.0, 2.0, 2.5][randi() % 4]
			type_hint = "волна sin(0.5 * x)"
			solution_hint = "%s * sin(0.5 * x)" % str(amp)
			fn = func(x): return amp * sin(0.5 * x)
		elif kind == 2:
			var k = [-1.4, -1.1, 1.1, 1.4][randi() % 4]
			type_hint = "корень вида k * sqrt(x)"
			solution_hint = "%s * sqrt(x)" % str(k)
			fn = func(x): return k * sqrt(x)
		else:
			var a = [-0.02, -0.015, 0.015, 0.02][randi() % 4]
			type_hint = "парабола вида a * x^2"
			solution_hint = "%s * x^2" % str(a)
			fn = func(x): return a * x * x

		solution_path.clear()
		var ok = true
		var fy = fn.call(0.0)
		var i = 0
		while p_pos.x + (i / 4.0) <= 1550.0:
			var xr = (i / 4.0) / 64.0
			var pt = Vector2(p_pos.x + xr * 64.0, p_pos.y - (fn.call(xr) - fy) * 64.0)
			if xr <= 19.5 and (pt.y < 150.0 or pt.y > 860.0):
				ok = false
				break
			solution_path.append(pt)
			i += 1
		if ok:
			break

	var fy = fn.call(0.0)
	for gx in [float(randi_range(8, 11)), float(randi_range(16, 19))]:
		targets.append(Vector2(p_pos.x + gx * 64.0, p_pos.y - (fn.call(gx) - fy) * 64.0))
		targets_hit.append(false)

func _draw():
	if show_axes and stop_rolling_player:
		var p = player.global_position
		draw_line(Vector2(0, p.y), Vector2(1616, p.y), Color(0.1, 0.1, 0.1, 0.55), 2.5)
		draw_line(Vector2(p.x, 110), Vector2(p.x, 1016), Color(0.1, 0.1, 0.1, 0.55), 2.5)
		for step in range(-12, 24):
			if step == 0: continue
			var gx = p.x + step * 64.0
			var gy = p.y - step * 64.0
			if gx > 20 and gx < 1600:
				draw_line(Vector2(gx, p.y - 6), Vector2(gx, p.y + 6), Color(0.1, 0.1, 0.1, 0.6), 2.0)
				draw_string(custom_font, Vector2(gx - 6, p.y + 22), str(step), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.1, 0.1, 0.1, 0.7))
			if gy > 120 and gy < 980:
				draw_line(Vector2(p.x - 6, gy), Vector2(p.x + 6, gy), Color(0.1, 0.1, 0.1, 0.6), 2.0)
				draw_string(custom_font, Vector2(p.x + 10, gy + 5), str(step), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.1, 0.1, 0.1, 0.7))

	if stop_rolling_player:
		draw_circle(player.global_position, 12, Color.BLACK)
		for i in range(targets.size()):
			draw_circle(targets[i], 24, Color.FOREST_GREEN if targets_hit[i] else Color.CRIMSON)
			draw_circle(targets[i], 24, Color.BLACK, false, 2.5)
	if circles_created:
		for circ in colliders:
			draw_circle(circ[0], circ[1], Color.html("11EDDD8F"))

func _append_token(token: String) -> void:
	if is_firing: return
	game_won = false
	expression += token
	expr_len.append(token.length())
	expressionLabel.text = "y = " + expression

func _backspace() -> void:
	if is_firing or expr_len.is_empty(): return
	expression = expression.left(expression.length() - expr_len.pop_back())
	expressionLabel.text = "y = " + expression if expression != "" else ""

func compile_expression(raw_expr: String) -> Expression:
	var e := Expression.new()
	var fixed = raw_expr + ")".repeat(max(0, raw_expr.count("(") - raw_expr.count(")")))
	fixed = fixed.replace("cot(", "1.0/tan(")
	
	while fixed.find("∛(") != -1:
		var s = fixed.find("∛(")
		var d = 0
		var end_i = -1
		for i in range(s + 1, fixed.length()):
			if fixed[i] == "(": d += 1
			elif fixed[i] == ")":
				d -= 1
				if d == 0:
					end_i = i
					break
		if end_i == -1: break
		fixed = fixed.substr(0, s) + "pow(" + fixed.substr(s + 2, end_i - s - 2) + ", 1.0/3.0)" + fixed.substr(end_i + 1)

	var regex = RegEx.new()
	regex.compile("([a-zA-Z0-9_.]+)\\^(\\([^)]+\\)|[a-zA-Z0-9_.-]+)")
	while regex.search(fixed) != null:
		fixed = regex.sub(fixed, "pow($1, $2)")
		
	if e.parse(fixed, ["x"]) != OK:
		expressionLabel.text = "Ошибка в формуле!"
		return null
	return e

func _fire_pressed():
	if is_firing: return
	if game_won:
		get_tree().reload_current_scene()
		return
	if expression == "": return
	var expr_obj = compile_expression(expression)
	if expr_obj == null: return
	if current_line != null: current_line.queue_free()

	is_firing = true
	collided = false
	current_line = Line2D.new()
	current_line.width = 4.0
	current_line.default_color = Color.BLACK
	current_line.antialiased = true
	add_child(current_line)

	var sx = player.global_position.x
	var sy = player.global_position.y
	var fy = expr_obj.execute([0.0])
	fy = 0.0 if (expr_obj.has_execute_failed() or is_nan(fy) or is_inf(fy)) else fy * 64.0

	for i in range((1616 - sx) * 4.0):
		var xr = (i / 4.0) / 64.0
		var yr = expr_obj.execute([xr])
		if expr_obj.has_execute_failed() or is_nan(yr) or is_inf(yr): break
		var pt = Vector2(sx + xr * 64.0, sy - yr * 64.0 + fy)
		for t_i in range(targets.size()):
			if not targets_hit[t_i] and pt.distance_to(targets[t_i]) <= 26.0:
				targets_hit[t_i] = true
				queue_redraw()
		if collided or pt.y < 110 or pt.y > 1016: break
		current_line.add_point(pt)
		intersections.position = pt
		if i % (4 * speeds[speed_idx]) == 0:
			await get_tree().create_timer(0.001).timeout

	is_firing = false
	if targets_hit.all(func(h): return h):
		game_won = true
		expressionLabel.text = "ПОБЕДА! Обе цели поражены! Нажми «Огонь!»"
	elif targets_hit.any(func(h): return h):
		expressionLabel.text = "1 из 2 сбита! Добивай вторую: y = " + expression
		
func _collided_with_obstacle(body: Node2D):
	if not (body is CharacterBody2D): collided = true
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_tree().change_scene_to_file("res://scenes/select.tscn")
func _sin(): _append_token("sin(")
func _cos(): _append_token("cos(")
func _tan(): _append_token("tan(")
func _cot(): _append_token("cot(")
func _arcsin(): _append_token("asin(")
func _arcos(): _append_token("acos(")
func _arctan(): _append_token("atan(")
func _arccot(): _append_token("(PI/2-atan(")
func _sqr(): _append_token("x^2")
func _qub(): _append_token("x^3")
func _ypow(): _append_token("^")
func _sqrt(): _append_token("sqrt(")
func _qrt(): _append_token("∛(")
func _yrt(): _append_token("x")
func _0(): _append_token("0")
func _1(): _append_token("1")
func _2(): _append_token("2")
func _3(): _append_token("3")
func _4(): _append_token("4")
func _5(): _append_token("5")
func _6(): _append_token("6")
func _7(): _append_token("7")
func _8(): _append_token("8")
func _9(): _append_token("9")
func _add(): _append_token("+")
func _sub(): _append_token("-")
func _mul(): _append_token("*")
func _div(): _append_token("/")
func _dot(): _append_token(".")
