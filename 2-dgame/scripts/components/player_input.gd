extends RefCounted

## res://scripts/components/player_input.gd
## Story 2D-154: Oyuncu hareket niyetlerinin tek okuma noktası.
## Klavye/fare ve kontrolcü girdileri burada aynı niyete (intent) çevrilir; böylece
## iki cihaz da PlayerStateMachine'deki aynı hareket kurallarından geçer.
## Sabit tuş kontrolleri (KEY_*) eski davranışı korumak içindir ve yalnızca bu dosyada durur.

const STICK_DEADZONE: float = 0.15


static func _action(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)


static func _key(keycode: Key) -> bool:
	return Input.is_key_pressed(keycode) or Input.is_physical_key_pressed(keycode)


## Yatay hareket niyeti (-1.0 .. 1.0). Analog çubuk ölü bölgeyi aşarsa önceliklidir.
static func move_axis() -> float:
	var stick_axis: float = Input.get_axis("move_left", "move_right")
	if absf(stick_axis) > STICK_DEADZONE:
		return stick_axis
	if _action(&"move_left") or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		return -1.0
	if _action(&"move_right") or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		return 1.0
	return 0.0


static func jump_held() -> bool:
	return _action(&"jump") or _key(KEY_SPACE) or _key(KEY_W) or _key(KEY_UP) or _action(&"ui_up")


static func down_held() -> bool:
	return _action(&"move_down") or _key(KEY_S) or _key(KEY_DOWN) or _action(&"ui_down")


static func dash_held() -> bool:
	return _action(&"dash") or _key(KEY_SHIFT)


static func roll_held() -> bool:
	return _action(&"roll") or _key(KEY_ALT) or Input.is_key_pressed(KEY_C)


static func crouch_held() -> bool:
	return _action(&"crouch") or _key(KEY_CTRL)


## Savunma niyeti (yalnızca kalkan eldeyken anlamlıdır).
## Kural: kalkan eldeyken ağır saldırı girdisi savunmadır; tek istisna klavye tuşudur (K),
## o tuş ağır saldırı olarak kalır. Fare sağ tık ve kontrolcü (Y / RT) aynı kuralı izler.
static func defend_held() -> bool:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		return true
	if not _action(&"attack_heavy"):
		return false
	for event: InputEvent in InputMap.action_get_events(&"attack_heavy"):
		if event is InputEventKey:
			var key_event: InputEventKey = event as InputEventKey
			if key_event.physical_keycode != KEY_NONE and Input.is_physical_key_pressed(key_event.physical_keycode):
				return false
			if key_event.keycode != KEY_NONE and Input.is_key_pressed(key_event.keycode):
				return false
	return true
