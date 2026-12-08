extends RefCounted

## res://tests/player_test_rig.gd
## Oyuncu doğrulama scriptleri için ortak düzenek (Story 2D-154):
## zeminli küçük bir sahne kurar, üretim oyuncusunu (test_player.tscn) ekler ve
## klavye / fare / kontrolcü girdilerini gerçek InputEvent olarak benzetir.

const FLOOR_Y: float = 600.0
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_S, KEY_W, KEY_SPACE, KEY_SHIFT, KEY_CTRL, KEY_C, KEY_J, KEY_K]
const JOY_BUTTONS: Array[JoyButton] = [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_RIGHT_STICK]

var tree: SceneTree = null
var player: CharacterBody2D = null
var failed: bool = false
var seen: Array[int] = []


func setup(scene_tree: SceneTree) -> void:
	tree = scene_tree
	await tree.process_frame
	add_box(Vector2(0.0, FLOOR_Y + 20.0), Vector2(16000.0, 40.0))
	player = (load("res://scenes/combat/test_player.tscn") as PackedScene).instantiate()
	player.position = Vector2(0.0, FLOOR_Y - 4.0)
	tree.root.add_child(player)
	player.max_health = 100000
	player.current_health = 100000
	player.state_machine.state_changed.connect(func(_previous: int, current: int) -> void: seen.append(current))
	await settle()


func add_box(center: Vector2, size: Vector2, one_way: bool = false) -> StaticBody2D:
	var body: StaticBody2D = StaticBody2D.new()
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	shape.one_way_collision = one_way
	body.add_child(shape)
	body.position = center
	tree.root.add_child(body)
	return body


func frames(count: int) -> void:
	for i: int in range(count):
		await tree.physics_frame


func key(code: Key, pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func joy(button: JoyButton, pressed: bool) -> void:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)


func axis(joy_axis: JoyAxis, value: float) -> void:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.device = 0
	event.axis = joy_axis
	event.axis_value = value
	Input.parse_input_event(event)


func mouse_right(pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	Input.parse_input_event(event)


## Saldırı girdisini oyuncunun girdi işleyicisine doğrudan iletir
func attack_light() -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = "attack_light"
	event.pressed = true
	player._unhandled_input(event)


func release_all() -> void:
	for code: Key in KEYS:
		key(code, false)
	for button: JoyButton in JOY_BUTTONS:
		joy(button, false)
	axis(JOY_AXIS_LEFT_X, 0.0)
	mouse_right(false)
	if InputMap.has_action("roll"):
		Input.action_release("roll")


## Tüm girdileri bırakır, oyuncuyu temiz hâlde verilen noktaya (ayak hizası) koyar
## ve zemine oturmasını, bekleme sürelerinin (dash) dolmasını bekler.
func settle(x: float = 0.0, feet_y: float = FLOOR_Y) -> void:
	release_all()
	await frames(70)
	player.is_dead = false
	player.is_hurt = false
	player.is_attacking = false
	player.is_dashing = false
	player.is_sliding = false
	player.is_rolling = false
	player.is_crouching = false
	player.is_defending = false
	player.is_holding_shield = false
	player.is_rebelling = false
	player.can_move = true
	player.can_dash = true
	player.current_health = player.max_health
	player.set_collision_mask_value(2, true)
	player._set_collision_box(player.NORMAL_COL_SIZE, player.NORMAL_COL_POS)
	player._clear_drop_through_platform()
	player.velocity = Vector2.ZERO
	player.global_position = Vector2(x, feet_y - 4.0)
	for i: int in range(120):
		await tree.physics_frame
		if player.is_on_floor():
			break
	await frames(20)
	seen.clear()


func state() -> int:
	return player.state_machine.state


func state_text() -> String:
	return player.state_machine.state_name(state())


## Beklenen durumlar, görülen geçişler içinde bu sırayla (araya başkaları girebilir) geçiyor mu?
func seen_in_order(expected: Array) -> bool:
	var index: int = 0
	for value: int in seen:
		if index < expected.size() and value == int(expected[index]):
			index += 1
	return index == expected.size()


func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failed = true
		printerr("FAIL: " + message)


func finish(title: String) -> void:
	release_all()
	if failed:
		printerr("SONUÇ: %s BAŞARISIZ" % title)
		tree.quit(1)
	else:
		print("SONUÇ: %s BAŞARILI" % title)
		tree.quit(0)
