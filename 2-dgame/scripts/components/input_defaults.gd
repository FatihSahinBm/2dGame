extends RefCounted

## res://scripts/components/input_defaults.gd
## Oyun eylemlerinin varsayılan girdileri (Story 2D-116; player.gd'den taşındı).
## project.godot'ta eksik kalan eylemleri tamamlar; var olan eyleme dokunmaz.
## Hem InputRemap (açılışta) hem oyuncu (tek başına yüklenen test sahnelerinde) çağırır.

## Eylem -> varsayılan klavye tuşları (fiziksel tuş kodu)
const KEYS: Dictionary = {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"move_down": [KEY_S, KEY_DOWN],
	"jump": [KEY_SPACE, KEY_W],
	"dash": [KEY_SHIFT],
	"roll": [KEY_ALT, KEY_C],
	"crouch": [KEY_CTRL],
	"attack_light": [KEY_J],
	"attack_heavy": [KEY_K],
	"interact": [KEY_E],
	"drop_item": [KEY_G],
	"toggle_weapon": [KEY_1],
	"toggle_shield": [KEY_3, KEY_KP_3],
	"throw_secondary": [KEY_F],
	"cycle_secondary": [KEY_Q],
}

## Eylem -> varsayılan fare düğmeleri
const MOUSE: Dictionary = {
	"attack_light": [MOUSE_BUTTON_LEFT],
	"attack_heavy": [MOUSE_BUTTON_RIGHT],
}

## Savunma eylemi: kalkan eldeyken ağır saldırının klavye dışı girdileri (fare, kontrolcü) savunmadır
const BLOCK_ACTION: StringName = &"block"
const BLOCK_SOURCE_ACTION: StringName = &"attack_heavy"


static func ensure_actions() -> void:
	for action: String in KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code: Key in KEYS[action]:
			InputMap.action_add_event(action, key_event(code))
		for button: MouseButton in MOUSE.get(action, []):
			InputMap.action_add_event(action, mouse_event(button))

	# Eski sürümlerden kalan savunma eylemleri kaldırılır
	for legacy: String in ["ui_defend", "defend"]:
		if InputMap.has_action(legacy):
			InputMap.erase_action(legacy)

	if not InputMap.has_action(BLOCK_ACTION):
		InputMap.add_action(BLOCK_ACTION)
		for event: InputEvent in InputMap.action_get_events(BLOCK_SOURCE_ACTION):
			if not (event is InputEventKey):
				InputMap.action_add_event(BLOCK_ACTION, event.duplicate())

	# Sayısal tuş takımındaki 1 de kılıcı çeker (eski sabit tuş davranışı)
	if InputMap.has_action("toggle_weapon") and not InputMap.action_has_event("toggle_weapon", key_event(KEY_KP_1)):
		InputMap.action_add_event("toggle_weapon", key_event(KEY_KP_1))


static func key_event(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	return event


static func mouse_event(button: MouseButton) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	return event
