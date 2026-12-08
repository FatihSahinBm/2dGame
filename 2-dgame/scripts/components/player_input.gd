extends RefCounted

## res://scripts/components/player_input.gd
## Story 2D-154: Oyuncu hareket niyetlerinin tek okuma noktası.
## Klavye/fare ve kontrolcü girdileri burada aynı niyete (intent) çevrilir; böylece
## iki cihaz da PlayerStateMachine'deki aynı hareket kurallarından geçer.
## Story 2D-116: Yalnızca InputMap eylemleri okunur; sabit tuş kontrolü yoktur.
## Bu sayede yeniden atanan girdi çalışır ve eski tuş etkisini yitirir.

const STICK_DEADZONE: float = 0.15


static func _action(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)


## Yatay hareket niyeti (-1.0 .. 1.0). Analog çubuk ölü bölgeyi aşarsa önceliklidir;
## iki yön birden basılıysa sol önceliklidir.
static func move_axis() -> float:
	var stick_axis: float = Input.get_axis("move_left", "move_right")
	if absf(stick_axis) > STICK_DEADZONE:
		return stick_axis
	if _action(&"move_left"):
		return -1.0
	if _action(&"move_right"):
		return 1.0
	return 0.0


static func jump_held() -> bool:
	return _action(&"jump")


static func down_held() -> bool:
	return _action(&"move_down")


static func dash_held() -> bool:
	return _action(&"dash")


static func roll_held() -> bool:
	return _action(&"roll")


static func crouch_held() -> bool:
	return _action(&"crouch")


## Savunma niyeti (yalnızca kalkan eldeyken anlamlıdır). Varsayılan olarak ağır saldırının
## klavye dışı girdileridir (fare sağ tık, kontrolcü Y / RT); "block" eylemiyle değiştirilebilir.
static func defend_held() -> bool:
	return _action(&"block")
