extends Node2D

var score : int = 0
var exp_amount : float = 0.0      
var velocity_level : int = 1      
var max_velocity_level : int = 1  

var lives : int = 5               
var max_lives : int = 5

var game_started : bool = false
var is_game_over : bool = false

var cells : int = 20
var cell_size : int = 36 

var snake = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
var move_direction = Vector2.RIGHT
var next_direction = Vector2.RIGHT

var food_pos : Vector2 = Vector2.ZERO
var food_type : String = "normal"
var food_timer : float = 0.0      
var food_duration : float = 6.0   

# Соронзон чадварын хувьсагчууд
var magnet_active : bool = false
var magnet_timer : float = 0.0
var magnet_duration : float = 5.0 # 5 секунд ажиллана

var move_timer : float = 0.0
var move_delay : float = 0.35  

var apple_texture = load("res://apple.png")
var score_pop_scale : float = 1.0

# --- Загварын өнгөнүүд (эндээс тохируулж болно) ---
const BOARD_LIGHT := "e8f4ee"     # хөлгийн цайвар нүд 1
const BOARD_DARK := "d3e9db"      # хөлгийн цайвар нүд 2 (ялгаа бага, нүд амардаг)
const BOARD_BORDER := Color8(7, 67, 125)   # rgb(7,67,125) - гадуур хүрээ
const SNAKE_COLOR := "07437d"     # могойн үндсэн өнгө
const SNAKE_TAIL_COLOR := "3a7ab0" # сүүл бага зэрэг цайвар
const SNAKE_OUTLINE := Color(1, 1, 1, 0.85) # могойг тодруулах гэрэлт хүрээ

func _ready():
	randomize()
	spawn_food()

func _input(event):
	if is_game_over:
		if event.is_action_pressed("ui_accept"):
			restart_game()
		return

	if event is InputEventKey and event.pressed:
		if (event.keycode == KEY_UP or event.keycode == KEY_W) and move_direction != Vector2.DOWN:
			next_direction = Vector2.UP
			game_started = true
		elif (event.keycode == KEY_DOWN or event.keycode == KEY_S) and move_direction != Vector2.UP:
			next_direction = Vector2.DOWN
			game_started = true
		elif (event.keycode == KEY_LEFT or event.keycode == KEY_A) and move_direction != Vector2.RIGHT:
			next_direction = Vector2.LEFT
			game_started = true
		elif (event.keycode == KEY_RIGHT or event.keycode == KEY_D) and move_direction != Vector2.LEFT:
			next_direction = Vector2.RIGHT
			game_started = true

func _process(delta):
	if score_pop_scale > 1.0:
		score_pop_scale = move_toward(score_pop_scale, 1.0, delta * 3.0)
		queue_redraw()

	if game_started and not is_game_over and food_type != "normal":
		food_timer -= delta
		if food_timer <= 0:
			spawn_food()

	# SPACE товч дарахад соронзон чадвар идэвхжинэ (Хангалттай EXP-тэй үед)
	if Input.is_action_just_pressed("ui_select") or Input.is_key_pressed(KEY_SPACE):
		if not magnet_active and exp_amount >= 20.0:
			magnet_active = true
			magnet_timer = magnet_duration

	# Соронзон ажиллаж байх үеийн процессууд
	if magnet_active:
		magnet_timer -= delta
		# 5 секундын турш дундаж хэмжээний EXP-ийг аажмаар хасна
		exp_amount = max(0.0, exp_amount - (15.0 * delta))
		
		# Ойр орчимд (6 нүдний зай дотор) байгаа жимсийг могойн толгой руу татах
		var head = snake[0]
		var distance = abs(head.x - food_pos.x) + abs(head.y - food_pos.y)
		if distance <= 6:
			food_pos = head
			eat_food()
			
		if magnet_timer <= 0 or exp_amount <= 0:
			magnet_active = false

	# SHIFT товч дарахад хурд саарна
	if Input.is_key_pressed(KEY_SHIFT) and exp_amount > 0 and not magnet_active:
		exp_amount = max(0.0, exp_amount - (30.0 * delta)) 
		move_delay = min(move_delay + (0.15 * delta), 0.35)
		update_velocity_level()
		queue_redraw()
	elif not magnet_active:
		var target_delay = max(0.12, 0.35 - (int(score / 30) * 0.03))
		if move_delay > target_delay:
			move_delay = max(target_delay, move_delay - (0.4 * delta))
			update_velocity_level()
			queue_redraw()

	if not game_started or is_game_over:
		return

	move_timer += delta
	if move_timer >= move_delay:
		move_timer = 0.0
		move_direction = next_direction
		move_snake()

func update_velocity_level():
	if move_delay >= 0.30:
		velocity_level = 1
	elif move_delay >= 0.25:
		velocity_level = 2
	elif move_delay >= 0.20:
		velocity_level = 3
	elif move_delay >= 0.15:
		velocity_level = 4
	else:
		velocity_level = 5

	if velocity_level > max_velocity_level:
		max_velocity_level = velocity_level

func move_snake():
	var new_head = snake[0] + move_direction

	if new_head.x < 0 or new_head.x >= cells or new_head.y < 0 or new_head.y >= cells or new_head in snake:
		lose_life_or_game_over()
		return

	snake.push_front(new_head)

	if new_head == food_pos:
		eat_food()
	else:
		snake.pop_back()

	queue_redraw()

func eat_food():
	if food_type == "normal":
		score += 10
		exp_amount += 25.0        
		score_pop_scale = 1.4 
	elif food_type == "golden":
		score += 30
		exp_amount += 60.0        
		score_pop_scale = 1.6 
	elif food_type == "poison":
		lives -= 1
		score_pop_scale = 1.3
		if lives <= 0:
			game_over()
			return

	if score % 30 == 0:
		move_delay = max(0.12, move_delay - 0.03)
		
	update_velocity_level()
	spawn_food()

func lose_life_or_game_over():
	lives -= 1
	if lives > 0:
		snake = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
		move_direction = Vector2.RIGHT
		next_direction = Vector2.RIGHT
		move_delay = 0.35
	else:
		game_over()

func spawn_food():
	# Эхлээд жимсний төрлийг сонгоно
	var rand_val = randf()
	if rand_val < 0.70:
		food_type = "normal"
		food_timer = 0.0
	elif rand_val < 0.85:
		food_type = "golden"
		food_timer = food_duration
	else:
		food_type = "poison"
		food_timer = food_duration

	var valid_positions = []

	if food_type == "poison" and snake.size() > 0:
		# Хортой алим могойн толгойн ойролцоо (~3 нүдний зайд) гэнэт гарч ирнэ
		var head = snake[0]
		var radius = 3
		for x in range(max(1, head.x - radius), min(cells - 1, head.x + radius + 1)):
			for y in range(max(1, head.y - radius), min(cells - 1, head.y + radius + 1)):
				var pos = Vector2(x, y)
				if not (pos in snake):
					valid_positions.append(pos)

	elif food_type == "golden" and snake.size() > 0:
		# Алтан алим могойн толгойгоос ХОЛ зайд гарч ирнэ (Manhattan зайгаар шүүнэ)
		var head = snake[0]
		var far_distance = int(cells * 0.5)  # заавал хамгийн багадаа ийм зайтай байх ёстой
		for x in range(1, cells - 1):
			for y in range(1, cells - 1):
				var pos = Vector2(x, y)
				if not (pos in snake):
					var dist = abs(pos.x - head.x) + abs(pos.y - head.y)
					if dist >= far_distance:
						valid_positions.append(pos)

	# Тохирох зай олдоогүй (эсвэл normal) бол бүх талбайгаас сонгоно
	if valid_positions.size() == 0:
		for x in range(1, cells - 1):
			for y in range(1, cells - 1):
				var pos = Vector2(x, y)
				if not (pos in snake):
					valid_positions.append(pos)

	if valid_positions.size() > 0:
		food_pos = valid_positions[randi() % valid_positions.size()]

	queue_redraw()

func game_over():
	game_started = false
	is_game_over = true
	magnet_active = false
	queue_redraw()

func restart_game():
	is_game_over = false
	lives = 5
	snake = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
	move_direction = Vector2.RIGHT
	next_direction = Vector2.RIGHT
	score = 0
	exp_amount = 0.0
	velocity_level = 1
	max_velocity_level = 1
	move_delay = 0.35
	magnet_active = false
	spawn_food()
	queue_redraw()

func _draw():
	var viewport_size = get_viewport_rect().size
	
	var bar_height = 65.0
	
	var max_w = (viewport_size.x - 40) / cells
	var max_h = (viewport_size.y - bar_height - 30) / cells
	cell_size = int(min(max_w, max_h))
	cell_size = clamp(cell_size, 16, 36)
	
	var board_size = cells * cell_size
	
	var offset_x = (viewport_size.x - board_size) / 2.0
	var offset_y = bar_height + 15.0  
	var board_offset = Vector2(offset_x, offset_y)

	draw_ui_header(viewport_size, bar_height)

	# --- Хөлгийн нүднүүд (цайвар, нүд амардаг өнгө) ---
	for row in range(cells):
		for col in range(cells):
			var color = Color(BOARD_LIGHT) if (row + col) % 2 == 0 else Color(BOARD_DARK)
			var rect = Rect2(board_offset + Vector2(col * cell_size, row * cell_size), Vector2(cell_size, cell_size))
			draw_rect(rect, color)

	# --- Хөлгийн гадуур хүрээ rgb(7,67,125) ---
	draw_rect(Rect2(board_offset, Vector2(board_size, board_size)), BOARD_BORDER, false, 4.0)

	var food_center = board_offset + food_pos * cell_size + Vector2(cell_size / 2.0, cell_size / 2.0)
	var font = ThemeDB.fallback_font

	if food_type == "normal":
		# Улаан алим ч бусад жимстэй адил дугуй хүрээтэй болгосон
		draw_circle(food_center, cell_size / 2.0 - 0.5, Color("c1121f"))
		draw_circle(food_center, cell_size / 2.0 - 3.0, Color("fff3f0"))
		if apple_texture != null:
			var padding = 4.0
			var big_apple_rect = Rect2(board_offset + food_pos * cell_size + Vector2(padding, padding), Vector2(cell_size - padding * 2, cell_size - padding * 2))
			draw_texture_rect(apple_texture, big_apple_rect, false)
		else:
			draw_circle(food_center, cell_size / 2.0 - 4, Color.RED)
	elif food_type == "golden":
		draw_circle(food_center, cell_size / 2.0 - 0.5, Color("ffb703"))
		draw_circle(food_center, cell_size / 2.0 - 3, Color("ffea00"))
		draw_string(font, food_center + Vector2(-7, 7), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, int(cell_size * 0.85), Color.WHITE)
	elif food_type == "poison":
		draw_circle(food_center, cell_size / 2.0 - 0.5, Color("3a0ca3"))
		draw_circle(food_center, cell_size / 2.0 - 3, Color("7209b7"))
		draw_string(font, food_center + Vector2(-8, 7), "☠", HORIZONTAL_ALIGNMENT_LEFT, -1, int(cell_size * 0.75), Color("4cc9f0"))

	draw_snake_custom(board_offset)

	# Соронзон идэвхжсэн үед могойн эргэн тойронд гэрэлтсэн цагираг / хүрээ зурах
	if magnet_active:
		var head_pos = board_offset + snake[0] * cell_size
		draw_arc(head_pos + Vector2(cell_size/2, cell_size/2), cell_size * 1.8, 0, TAU, 32, Color(0, 245, 212, 0.7), 3.0)

	if is_game_over:
		draw_rect(Rect2(board_offset, Vector2(board_size, board_size)), Color(0, 0, 0, 0.7))
		var center_x = viewport_size.x / 2.0
		var center_y = offset_y + (board_size / 2.0)
		
		var text1 = "GAME OVER"
		var text_score = "FINAL SCORE: " + str(score) + "  |  MAX SPEED: Lvl " + str(max_velocity_level)
		var text2 = "Press SPACE to Restart"
		
		var string_size1 = font.get_string_size(text1, HORIZONTAL_ALIGNMENT_LEFT, -1, 40)
		var string_size_score = font.get_string_size(text_score, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
		var string_size2 = font.get_string_size(text2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
		
		draw_string(font, Vector2(center_x - string_size1.x / 2.0, center_y - 30), text1, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color("ff4d4d"))
		draw_string(font, Vector2(center_x - string_size_score.x / 2.0, center_y + 15), text_score, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffea00"))
		draw_string(font, Vector2(center_x - string_size2.x / 2.0, center_y + 55), text2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)

func draw_ui_header(viewport_size: Vector2, bar_height: float):
	var font = ThemeDB.fallback_font
	
	var bar_rect = Rect2(Vector2(0, 0), Vector2(viewport_size.x, bar_height))
	draw_rect(bar_rect, Color(0.07, 0.26, 0.49, 0.95)) 

	var center_x = viewport_size.x / 2.0
	
	var score_text = "Score: " + str(score)
	var lives_text = "Lives: " + "❤️ ".repeat(lives)
	var vel_text = "Velocity: Lvl " + str(velocity_level)
	
	var exp_text = "EXP: " + str(int(exp_amount))
	if magnet_active:
		exp_text += " [MAGNET: " + String.num(magnet_timer, 1) + "s]"
	else:
		exp_text += " (Shift: Slow | Space: Magnet)"

	draw_string(font, Vector2(30, 26), score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("ffea00"))
	draw_string(font, Vector2(30, 50), lives_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("ff4d4d"))
	
	draw_string(font, Vector2(center_x - 60, 26), vel_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("00f5d4"))
	draw_string(font, Vector2(center_x - 60, 50), exp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("00f5d4") if magnet_active else Color("70e000"))

func draw_snake_custom(board_offset: Vector2):
	for i in range(snake.size()):
		var segment = snake[i]
		var rect_pos = board_offset + segment * cell_size
		var center = rect_pos + Vector2(cell_size / 2.0, cell_size / 2.0)

		if i == 0:
			# --- Толгойн ард бага зэрэг сүүдэр (гарч ирсэн мэт харагдуулна) ---
			draw_rect(Rect2(rect_pos + Vector2(2, 3), Vector2(cell_size, cell_size)), Color(0, 0, 0, 0.12))

			var head_style = StyleBoxFlat.new()
			head_style.bg_color = Color(SNAKE_COLOR)
			head_style.set_border_width_all(2)
			head_style.border_color = SNAKE_OUTLINE
			
			if move_direction == Vector2.RIGHT:
				head_style.set_corner_radius_all(4)
				head_style.corner_radius_top_right = 14
				head_style.corner_radius_bottom_right = 14
			elif move_direction == Vector2.LEFT:
				head_style.set_corner_radius_all(4)
				head_style.corner_radius_top_left = 14
				head_style.corner_radius_bottom_left = 14
			elif move_direction == Vector2.UP:
				head_style.set_corner_radius_all(4)
				head_style.corner_radius_top_left = 14
				head_style.corner_radius_top_right = 14
			elif move_direction == Vector2.DOWN:
				head_style.set_corner_radius_all(4)
				head_style.corner_radius_bottom_left = 14
				head_style.corner_radius_bottom_right = 14
				
			draw_style_box(head_style, Rect2(rect_pos, Vector2(cell_size, cell_size)))
			draw_snake_face(center, move_direction)

		elif i == snake.size() - 1:
			var prev_segment = snake[i - 1]
			var tail_dir = (prev_segment - segment).normalized()
			
			var tail_style = StyleBoxFlat.new()
			tail_style.bg_color = Color(SNAKE_TAIL_COLOR)
			tail_style.set_border_width_all(2)
			tail_style.border_color = SNAKE_OUTLINE
			
			if tail_dir == Vector2.RIGHT:
				tail_style.corner_radius_top_left = 12
				tail_style.corner_radius_bottom_left = 12
			elif tail_dir == Vector2.LEFT:
				tail_style.corner_radius_top_right = 12
				tail_style.corner_radius_bottom_right = 12
			elif tail_dir == Vector2.UP:
				tail_style.corner_radius_bottom_left = 12
				tail_style.corner_radius_bottom_right = 12
			elif tail_dir == Vector2.DOWN:
				tail_style.corner_radius_top_left = 12
				tail_style.corner_radius_top_right = 12
				
			draw_style_box(tail_style, Rect2(rect_pos + Vector2(2, 2), Vector2(cell_size - 4, cell_size - 4)))

		else:
			var body_style = StyleBoxFlat.new()
			body_style.bg_color = Color(SNAKE_COLOR)
			body_style.set_corner_radius_all(6)
			body_style.set_border_width_all(2)
			body_style.border_color = SNAKE_OUTLINE
			draw_style_box(body_style, Rect2(rect_pos + Vector2(1, 1), Vector2(cell_size - 2, cell_size - 2)))

func draw_snake_face(center: Vector2, dir: Vector2):
	var eye_color = Color.WHITE
	var pupil_color = Color.BLACK
	var tongue_color = Color("d90429")

	var eye_offset1 = Vector2.ZERO
	var eye_offset2 = Vector2.ZERO
	var tongue_start = Vector2.ZERO
	var tongue_end = Vector2.ZERO

	if dir == Vector2.RIGHT:
		eye_offset1 = Vector2(4, -8)
		eye_offset2 = Vector2(4, 8)
		tongue_start = center + Vector2(14, 0)
		tongue_end = tongue_start + Vector2(8, 0)
	elif dir == Vector2.LEFT:
		eye_offset1 = Vector2(-4, -8)
		eye_offset2 = Vector2(-4, 8)
		tongue_start = center + Vector2(-14, 0)
		tongue_end = tongue_start + Vector2(-8, 0)
	elif dir == Vector2.UP:
		eye_offset1 = Vector2(-8, -4)
		eye_offset2 = Vector2(8, -4)
		tongue_start = center + Vector2(0, -14)
		tongue_end = tongue_start + Vector2(0, -8)
	elif dir == Vector2.DOWN:
		eye_offset1 = Vector2(-8, 4)
		eye_offset2 = Vector2(8, 4)
		tongue_start = center + Vector2(0, 14)
		tongue_end = tongue_start + Vector2(0, 8)

	draw_circle(center + eye_offset1, 4, eye_color)
	draw_circle(center + eye_offset1, 2, pupil_color)
	draw_circle(center + eye_offset2, 4, eye_color)
	draw_circle(center + eye_offset2, 2, pupil_color)

	draw_line(tongue_start, tongue_end, tongue_color, 2.0)
