extends Node

## res://scripts/autoloads/input_remap.gd
## Story 2D-116: Klavye ve Kontrolcü Tuşlarını Yeniden Atama.
## Düzenlenebilir eylemlerin girdilerini değiştirir, çakışmaları çözer, varsayılana döndürür
## ve yalnızca değiştirilen eylemleri user://game_settings.json içine kaydeder.
##
## Atama kuralı: bir eylemin bir cihaz sınıfındaki (klavye/fare veya kontrolcü) girdileri,
## atanan tek girdiyle değiştirilir. Hareket eylemlerinde sol çubuk ekseni korunur.
## Çakışma kuralı: atanan girdi başka düzenlenebilir eylemlerden alınır; girdisiz kalacak
## eyleme bu eylemin eski girdisi verilir. Verilecek eski girdi yoksa atama reddedilir;
## hiçbir eylem sessizce erişilemez kalmaz.

signal bindings_changed()

const InputDefaults = preload("res://scripts/components/input_defaults.gd")
const InputLabels = preload("res://scripts/components/input_labels.gd")

const SETTINGS_PATH: String = "user://game_settings.json"
const SETTINGS_KEY: String = "input_bindings"

enum Result { OK, REASSIGNED, RESERVED, WOULD_UNBIND, INVALID }

## Menüde bu sırayla listelenen, yeniden atanabilir eylemler
const EDITABLE: Array[String] = [
	"move_left", "move_right", "move_down", "jump", "dash", "roll", "crouch",
	"attack_light", "attack_heavy", "block", "toggle_shield", "toggle_weapon",
	"interact", "throw_secondary", "cycle_secondary", "use_health_potion", "use_mana_potion", "drop_item",
]
## Girdileri hiçbir eyleme atanamayan eylemler
const RESERVED_ACTIONS: Array[String] = ["pause"]
## Düzenlenemeyen kısayollar: aynı girdi atanabilir ama kullanıcıya bildirilir
const FIXED_ACTIONS: Array[String] = ["toggle_inventory", "toggle_quest_log", "toggle_codex", "dialogue_skip"]
## Bağlamları ayrı olduğu için aynı girdiyi paylaşabilen eylem çiftleri
const SHARE_ALLOWED: Array = [["attack_heavy", "block"]]

## İpucu metinlerindeki varsayılan tuş kalıpları: eylem -> [[kalıp, yeni biçim], ...]
const PROMPT_PATTERNS: Dictionary = {
	"interact": [["[E]", "[%s]"]],
	"jump": [["[Space x2]", "[%s x2]"], ["[Space]", "[%s]"], ["[Boşluk]", "[%s]"]],
	"dash": [["[Shift]", "[%s]"], ["Shift: Dash", "%s: Dash"]],
	"crouch": [["[Ctrl]", "[%s]"], ["Ctrl: Eğil", "%s: Eğil"]],
	"attack_light": [["[Sol Tık / J]", "[%s]"], ["[Sol Tık]", "[%s]"], ["[Left Click]", "[%s]"], ["Sol Tık:", "%s:"]],
	"attack_heavy": [["[Sağ Tık / K]", "[%s]"], ["[Sağ Tık]", "[%s]"], ["[Right Click]", "[%s]"], ["Sağ Tık:", "%s:"]],
	"drop_item": [["[G]", "[%s]"]],
	"throw_secondary": [["[F]", "[%s]"]],
	"cycle_secondary": [["[Q]", "[%s]"]],
}
const MOVE_PATTERNS: Array[String] = ["[A / D]", "[A/D]"]

var settings_path: String = SETTINGS_PATH
var _defaults: Dictionary = {} # eylem -> Array[InputEvent]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputDefaults.ensure_actions()
	_snapshot_defaults()
	load_bindings()


func _snapshot_defaults() -> void:
	_defaults.clear()
	for action: String in EDITABLE:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var events: Array[InputEvent] = []
		for event: InputEvent in InputMap.action_get_events(action):
			events.append(event.duplicate())
		_defaults[action] = events


# --- Sorgular ---------------------------------------------------------------

## Eylemin verilen cihaz sınıfındaki girdileri. replaceable_only: atamanın değiştirdiği girdiler
## (sol çubuk eksenleri hariç).
func get_events(action: String, device_class: String, replaceable_only: bool = false) -> Array[InputEvent]:
	var result: Array[InputEvent] = []
	if not InputMap.has_action(action):
		return result
	for event: InputEvent in InputMap.action_get_events(action):
		if InputLabels.class_of(event) != device_class:
			continue
		if replaceable_only and InputLabels.is_left_stick(event):
			continue
		result.append(event)
	return result


## Menüde ve ipuçlarında gösterilecek etiket; girdisi yoksa boş döner.
func get_label(action: String, device_class: String = InputLabels.KBM, pad_type: int = InputLabels.PAD_XBOX) -> String:
	var events: Array[InputEvent] = get_events(action, device_class, true)
	if events.is_empty():
		events = get_events(action, device_class)
	var parts: PackedStringArray = PackedStringArray()
	for event: InputEvent in events:
		var text: String = InputLabels.label(event, pad_type)
		if not text.is_empty() and not parts.has(text):
			parts.append(text)
	return " / ".join(parts)


func is_customized(action: String, device_class: String = "") -> bool:
	if not _defaults.has(action):
		return false
	var current: Array = _signature(InputMap.action_get_events(action), device_class)
	return current != _signature(_defaults[action], device_class)


func action_display_name(action: String) -> String:
	return tr("ACTION_" + action.to_upper())


# --- Atama ------------------------------------------------------------------

## Girdiyi eyleme atar. Dönen sözlük: result (Result), label, taken_from, given_old_to,
## old_label, shared_with, blocked_by (hepsi eylem adı listesi / metin).
func rebind(action: String, raw_event: InputEvent, pad_type: int = InputLabels.PAD_XBOX) -> Dictionary:
	var report: Dictionary = {"result": Result.INVALID, "label": "", "taken_from": [], "given_old_to": [], "old_label": "", "shared_with": [], "blocked_by": []}
	var event: InputEvent = InputLabels.normalize(raw_event)
	if event == null or not EDITABLE.has(action) or InputLabels.is_left_stick(event):
		return report
	var device_class: String = InputLabels.class_of(event)
	report["label"] = InputLabels.label(event, pad_type)

	for reserved: String in RESERVED_ACTIONS:
		if _has_event(reserved, event):
			report["result"] = Result.RESERVED
			report["blocked_by"] = [reserved]
			return report

	var old_events: Array[InputEvent] = get_events(action, device_class, true)
	var holders: Array[String] = []
	for other: String in EDITABLE:
		if other != action and not _may_share(action, other) and _has_event(other, event):
			holders.append(other)

	# Bu cihaz sınıfında girdisiz kalacak eyleme verilecek eski girdi yoksa atama yapılmaz
	# (sol çubuğu kalan hareket eylemi erişilebilir sayılır)
	var need_old: Array[String] = []
	for other: String in holders:
		if get_events(other, device_class).size() <= 1:
			need_old.append(other)
	if not need_old.is_empty() and old_events.is_empty():
		report["result"] = Result.WOULD_UNBIND
		report["blocked_by"] = need_old
		return report

	for other: String in holders:
		_remove_event(other, event)
	for other: String in need_old:
		InputMap.action_add_event(other, old_events[0].duplicate())
	for old: InputEvent in old_events:
		InputMap.action_erase_event(action, old)
	if not _has_event(action, event):
		InputMap.action_add_event(action, event)

	report["taken_from"] = holders
	report["given_old_to"] = need_old
	if not old_events.is_empty():
		report["old_label"] = InputLabels.label(old_events[0], pad_type)
	for fixed: String in FIXED_ACTIONS:
		if _has_event(fixed, event):
			report["shared_with"].append(fixed)
	report["result"] = Result.REASSIGNED if not holders.is_empty() else Result.OK
	save_bindings()
	bindings_changed.emit()
	return report


## Tüm düzenlenebilir eylemleri başlangıç girdilerine döndürür.
func reset_to_defaults() -> void:
	for action: String in EDITABLE:
		_set_events(action, _defaults.get(action, []))
	save_bindings()
	bindings_changed.emit()


# --- İpucu metinleri ---------------------------------------------------------

## Metindeki varsayılan tuş kalıplarını, yeniden atanmış eylemlerin güncel etiketiyle değiştirir.
## Atanmamış eylemlerin kalıplarına dokunmaz (onları InputControllerManager çevirir).
func rewrite_prompt(text: String, device_class: String = InputLabels.KBM, pad_type: int = InputLabels.PAD_XBOX) -> String:
	var replacements: Array[String] = []
	var result: String = text
	for action: String in PROMPT_PATTERNS:
		if not is_customized(action, device_class):
			continue
		var action_label: String = get_label(action, device_class, pad_type)
		for pair: Array in PROMPT_PATTERNS[action]:
			result = _stash(result, str(pair[0]), str(pair[1]) % action_label, replacements)
	if is_customized("move_left", device_class) or is_customized("move_right", device_class):
		var move_label: String = "[%s / %s]" % [get_label("move_left", device_class, pad_type), get_label("move_right", device_class, pad_type)]
		for pattern: String in MOVE_PATTERNS:
			result = _stash(result, pattern, move_label, replacements)
	# Yer tutucular en sonda açılır: bir etiketin başka bir kalıpla yeniden eşleşmesi önlenir
	for i: int in range(replacements.size()):
		result = result.replace(_placeholder(i), replacements[i])
	return result


func _stash(text: String, pattern: String, replacement: String, replacements: Array[String]) -> String:
	if not text.contains(pattern):
		return text
	replacements.append(replacement)
	return text.replace(pattern, _placeholder(replacements.size() - 1))


func _placeholder(index: int) -> String:
	return "\u0001%d\u0002" % index


# --- Kalıcılık ---------------------------------------------------------------

func save_bindings() -> void:
	var settings: Dictionary = _read_settings()
	var custom: Dictionary = {}
	for action: String in EDITABLE:
		if is_customized(action):
			custom[action] = _signature(InputMap.action_get_events(action))
	if custom.is_empty():
		settings.erase(SETTINGS_KEY)
	else:
		settings[SETTINGS_KEY] = custom
	var file: FileAccess = FileAccess.open(settings_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(settings, "\t"))
		file.close()


func load_bindings() -> void:
	var saved: Variant = _read_settings().get(SETTINGS_KEY, {})
	if not (saved is Dictionary):
		return
	for action: String in EDITABLE:
		if not (saved as Dictionary).has(action) or not ((saved as Dictionary)[action] is Array):
			continue
		var events: Array[InputEvent] = []
		for entry: Variant in (saved as Dictionary)[action]:
			var event: InputEvent = InputLabels.from_dict(entry) if entry is Dictionary else null
			if event != null:
				events.append(event)
		if not events.is_empty(): # Bozuk kayıt eylemi girdisiz bırakmaz
			_set_events(action, events)
	bindings_changed.emit()


func _read_settings() -> Dictionary:
	if not FileAccess.file_exists(settings_path):
		return {}
	var file: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
	if not file:
		return {}
	var json: JSON = JSON.new()
	var parsed: bool = json.parse(file.get_as_text()) == OK and json.data is Dictionary
	file.close()
	return json.data if parsed else {}


# --- Yardımcılar -------------------------------------------------------------

func _set_events(action: String, events: Array) -> void:
	InputMap.action_erase_events(action)
	for event: InputEvent in events:
		InputMap.action_add_event(action, event.duplicate())


func _has_event(action: String, event: InputEvent) -> bool:
	if not InputMap.has_action(action):
		return false
	for existing: InputEvent in InputMap.action_get_events(action):
		if InputLabels.same(existing, event):
			return true
	return false


func _remove_event(action: String, event: InputEvent) -> void:
	for existing: InputEvent in InputMap.action_get_events(action):
		if InputLabels.same(existing, event):
			InputMap.action_erase_event(action, existing)


func _may_share(a: String, b: String) -> bool:
	for pair: Array in SHARE_ALLOWED:
		if pair.has(a) and pair.has(b):
			return true
	return false


## Karşılaştırma ve kayıt için sade temsil; device_class verilirse yalnızca o sınıf
func _signature(events: Array, device_class: String = "") -> Array:
	var result: Array = []
	for event: InputEvent in events:
		if device_class.is_empty() or InputLabels.class_of(event) == device_class:
			result.append(InputLabels.to_dict(event))
	return result
