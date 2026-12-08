extends RefCounted

## res://scripts/components/input_labels.gd
## Story 2D-116: Girdi olaylarını sınıflandırır, sadeleştirir, kaydedilebilir sözlüğe çevirir
## ve ekranda gösterilecek etikete dönüştürür. Durum tutmaz; tüm işlevler statiktir.

const KBM: String = "kbm" # Klavye / fare
const PAD: String = "pad" # Kontrolcü

const PAD_XBOX: int = 1
const PAD_PLAYSTATION: int = 2
const PAD_NINTENDO: int = 4

const AXIS_PRESS_THRESHOLD: float = 0.6

const _XBOX: Dictionary = {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "VIEW", JOY_BUTTON_GUIDE: "GUIDE", JOY_BUTTON_START: "START",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-Pad ↑", JOY_BUTTON_DPAD_DOWN: "D-Pad ↓",
	JOY_BUTTON_DPAD_LEFT: "D-Pad ←", JOY_BUTTON_DPAD_RIGHT: "D-Pad →",
}
const _PLAYSTATION: Dictionary = {
	JOY_BUTTON_A: "✕", JOY_BUTTON_B: "◯", JOY_BUTTON_X: "▢", JOY_BUTTON_Y: "△",
	JOY_BUTTON_BACK: "SHARE", JOY_BUTTON_START: "OPTIONS",
	JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
}
const _NINTENDO: Dictionary = {
	JOY_BUTTON_A: "B", JOY_BUTTON_B: "A", JOY_BUTTON_X: "Y", JOY_BUTTON_Y: "X",
	JOY_BUTTON_BACK: "MINUS", JOY_BUTTON_START: "PLUS",
	JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R",
}
const _TRIGGERS: Dictionary = {
	PAD_XBOX: ["LT", "RT"], PAD_PLAYSTATION: ["L2", "R2"], PAD_NINTENDO: ["ZL", "ZR"],
}


static func class_of(event: InputEvent) -> String:
	if event is InputEventKey or event is InputEventMouseButton:
		return KBM
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return PAD
	return ""


## Sol çubuk ekseni mi? (hareket eylemlerinde atamadan bağımsız korunur)
static func is_left_stick(event: InputEvent) -> bool:
	return event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]


## Dinleme sırasında gelen ham olay yeni bir "basış" ise atanabilir sade olayı, değilse null döner
## (bırakma, tuş tekrarı, eşik altı eksen hareketi atanmaz).
static func capture(event: InputEvent) -> InputEvent:
	if event is InputEventKey and (not (event as InputEventKey).pressed or (event as InputEventKey).echo):
		return null
	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		return null
	if event is InputEventJoypadButton and not (event as InputEventJoypadButton).pressed:
		return null
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < AXIS_PRESS_THRESHOLD:
		return null
	return normalize(event)


## Olayı atanabilir sade biçime çevirir (yalnızca tuş/düğme/eksen kimliği kalır);
## atanamayan olay için null döner (fare tekerleği, kimliksiz tuş, yönsüz eksen).
static func normalize(event: InputEvent) -> InputEvent:
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		if code == KEY_NONE:
			return null
		var clean_key: InputEventKey = InputEventKey.new()
		clean_key.physical_keycode = code
		return clean_key
	if event is InputEventMouseButton:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if mouse.button_index in [MOUSE_BUTTON_NONE, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return null
		var clean_mouse: InputEventMouseButton = InputEventMouseButton.new()
		clean_mouse.button_index = mouse.button_index
		return clean_mouse
	if event is InputEventJoypadButton:
		var clean_button: InputEventJoypadButton = InputEventJoypadButton.new()
		clean_button.device = -1
		clean_button.button_index = (event as InputEventJoypadButton).button_index
		return clean_button
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		if is_zero_approx(motion.axis_value):
			return null
		var clean_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		clean_motion.device = -1
		clean_motion.axis = motion.axis
		clean_motion.axis_value = signf(motion.axis_value)
		return clean_motion
	return null


static func same(a: InputEvent, b: InputEvent) -> bool:
	return a != null and b != null and to_dict(a) == to_dict(b)


static func to_dict(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		return {"t": "key", "v": int(key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)}
	if event is InputEventMouseButton:
		return {"t": "mouse", "v": int((event as InputEventMouseButton).button_index)}
	if event is InputEventJoypadButton:
		return {"t": "joy", "v": int((event as InputEventJoypadButton).button_index)}
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		return {"t": "axis", "v": int(motion.axis), "d": int(signf(motion.axis_value))}
	return {}


static func from_dict(data: Dictionary) -> InputEvent:
	var value: int = int(data.get("v", -1))
	if value < 0:
		return null
	match str(data.get("t", "")):
		"key":
			var key: InputEventKey = InputEventKey.new()
			key.physical_keycode = value as Key
			return key
		"mouse":
			var mouse: InputEventMouseButton = InputEventMouseButton.new()
			mouse.button_index = value as MouseButton
			return mouse
		"joy":
			var button: InputEventJoypadButton = InputEventJoypadButton.new()
			button.device = -1
			button.button_index = value as JoyButton
			return button
		"axis":
			var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
			motion.device = -1
			motion.axis = value as JoyAxis
			motion.axis_value = -1.0 if int(data.get("d", 1)) < 0 else 1.0
			return motion
	return null


## Ekranda gösterilecek kısa etiket. pad_type: InputControllerManager.GamepadType değeri.
static func label(event: InputEvent, pad_type: int = PAD_XBOX) -> String:
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		# Klavye düzenine göre tuş adı; başsız (headless) çalışmada düzen sorgusu desteklenmez
		var layout_code: Key = KEY_NONE if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(code)
		return OS.get_keycode_string(layout_code if layout_code != KEY_NONE else code)
	if event is InputEventMouseButton:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return TranslationServer.translate(&"KEYBIND_MOUSE_LEFT")
			MOUSE_BUTTON_RIGHT:
				return TranslationServer.translate(&"KEYBIND_MOUSE_RIGHT")
			MOUSE_BUTTON_MIDDLE:
				return TranslationServer.translate(&"KEYBIND_MOUSE_MIDDLE")
		return str(TranslationServer.translate(&"KEYBIND_MOUSE_OTHER")) % (event as InputEventMouseButton).button_index
	if event is InputEventJoypadButton:
		var button: JoyButton = (event as InputEventJoypadButton).button_index
		var family: Dictionary = _PLAYSTATION if pad_type == PAD_PLAYSTATION else (_NINTENDO if pad_type == PAD_NINTENDO else {})
		return str(family.get(button, _XBOX.get(button, "B%d" % button)))
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		if motion.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			var names: Array = _TRIGGERS.get(pad_type, _TRIGGERS[PAD_XBOX])
			return str(names[0] if motion.axis == JOY_AXIS_TRIGGER_LEFT else names[1])
		var stick: StringName = &"KEYBIND_STICK_LEFT" if motion.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] else &"KEYBIND_STICK_RIGHT"
		var horizontal: bool = motion.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X]
		var arrow: String = ("←" if motion.axis_value < 0.0 else "→") if horizontal else ("↑" if motion.axis_value < 0.0 else "↓")
		return "%s %s" % [TranslationServer.translate(stick), arrow]
	return ""
