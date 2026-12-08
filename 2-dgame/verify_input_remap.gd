extends SceneTree

## res://verify_input_remap.gd
## Story 2D-116: Klavye ve Kontrolcü Tuşlarını Yeniden Atama.
## Gerçek InputMap, gerçek InputEvent'ler ve üretim oyuncusuyla çalışır. Ayarları geçici bir
## dosyaya yazar; oyuncunun gerçek user://game_settings.json dosyasına dokunmaz.
## Çalıştırma: godot --headless --path . --script res://verify_input_remap.gd

const Rig = preload("res://tests/player_test_rig.gd")
const InputDefaults = preload("res://scripts/components/input_defaults.gd")
const L = preload("res://scripts/components/input_labels.gd")
const TEST_SETTINGS: String = "user://verify_input_remap_settings.json"

var _rig: Rig = Rig.new()
var _remap: Node = null
var _icm: Node = null


func _initialize() -> void:
	print("\n=== TEST: Tuş Yeniden Atama (2D-116) ===")
	await _rig.setup(self)
	_remap = root.get_node_or_null("InputRemap")
	_icm = root.get_node_or_null("InputControllerManager")
	_rig.check(_remap != null and _icm != null, "InputRemap ve InputControllerManager otomatik yükleniyor.")
	if _remap == null or _icm == null:
		_rig.finish("TUŞ YENİDEN ATAMA TESTİ")
		return
	_remap.settings_path = TEST_SETTINGS
	_write_json({"controller_settings": {"vibration_enabled": false}})
	_remap.reset_to_defaults()

	_test_listing()
	await _test_rebind_works_in_game()
	_test_conflicts()
	_test_prompts()
	_test_persistence_and_reset()
	await _test_dialog()

	_remap.reset_to_defaults()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	_rig.finish("TUŞ YENİDEN ATAMA TESTİ")


## 1. Hareket, zıplama, saldırı, etkileşim, kaçınma ve eşya kullanımı listelenir
func _test_listing() -> void:
	var required: Array[String] = ["move_left", "move_right", "jump", "attack_light", "attack_heavy", "interact", "dash", "roll", "throw_secondary", "use_health_potion"]
	var listed: bool = true
	for action: String in required:
		if not _remap.EDITABLE.has(action):
			listed = false
	_rig.check(listed, "Hareket, zıplama, saldırı, etkileşim, kaçınma ve eşya eylemleri düzenlenebilir listede.")
	var named: bool = true
	var bound: bool = true
	for locale: String in ["tr", "en"]:
		TranslationServer.set_locale(locale)
		for action: String in _remap.EDITABLE:
			var display: String = _remap.action_display_name(action)
			if display.is_empty() or display.begins_with("ACTION_"):
				named = false
			if _remap.get_label(action, L.KBM).is_empty():
				bound = false
	TranslationServer.set_locale("tr")
	_rig.check(named, "Her eylemin Türkçe ve İngilizce görünen adı var (%d eylem)." % _remap.EDITABLE.size())
	_rig.check(bound, "Her eylemin varsayılan klavye/fare girdisi ve etiketi var.")
	_rig.check(_remap.get_label("jump", L.KBM) == "Space / W / Up" and _remap.get_label("jump", L.PAD) == "A" and _remap.get_label("attack_light", L.KBM).begins_with("Sol Tık"), "Varsayılan etiketler doğru (Zıpla: %s | %s)." % [_remap.get_label("jump", L.KBM), _remap.get_label("jump", L.PAD)])


## 2. Değiştirilen girdi oyun içinde çalışır; eski tuş etkisini yitirir
func _test_rebind_works_in_game() -> void:
	var p: CharacterBody2D = _rig.player
	var report: Dictionary = _remap.rebind("jump", _key(KEY_H))
	_rig.check(report["result"] == _remap.Result.OK and _remap.get_label("jump", L.KBM) == "H", "Zıpla klavyede H tuşuna atandı; menü etiketi 'H'.")
	await _rig.settle()
	_rig.key(KEY_H, true)
	await _rig.frames(4)
	_rig.key(KEY_H, false)
	_rig.check(p.velocity.y < -300.0, "Yeni tuş (H) oyuncuyu zıplatıyor.")
	await _rig.settle()
	_rig.key(KEY_SPACE, true)
	_rig.key(KEY_W, true)
	await _rig.frames(6)
	_rig.check(p.is_on_floor() and p.velocity.y >= 0.0, "Eski tuşlar (Space, W) artık zıplatmıyor.")
	_rig.release_all()
	_rig.check(_remap.get_label("jump", L.PAD) == "A", "Klavye ataması kontrolcü girdisini değiştirmedi (A).")

	_remap.rebind("dash", _joy(JOY_BUTTON_GUIDE))
	await _rig.settle()
	_rig.joy(JOY_BUTTON_GUIDE, true)
	await _rig.frames(4)
	_rig.joy(JOY_BUTTON_GUIDE, false)
	_rig.check(p.is_dashing or p.state_machine.previous_state == p.state_machine.State.DASH, "Kontrolcüde yeniden atanan atılma düğmesi çalışıyor.")
	await _rig.settle()
	_rig.joy(JOY_BUTTON_B, true)
	await _rig.frames(4)
	_rig.joy(JOY_BUTTON_B, false)
	_rig.check(not p.is_dashing, "Kontrolcüde eski atılma düğmesi (B) etkisiz.")
	_remap.reset_to_defaults()


## 3. Çakışmalar açıklanır ve hiçbir eylem sessizce girdisiz kalmaz
func _test_conflicts() -> void:
	var swap: Dictionary = _remap.rebind("dash", _key(KEY_E))
	_rig.check(swap["result"] == _remap.Result.REASSIGNED and swap["taken_from"] == ["interact"] and swap["given_old_to"] == ["interact"], "E tuşu Atıl'a atanınca Etkileşim'den alındığı raporlanıyor.")
	_rig.check(_remap.get_label("dash", L.KBM) == "E" and _remap.get_label("interact", L.KBM) == "Shift", "Tek girdisi alınan Etkileşim, Atıl'ın eski tuşunu (Shift) aldı: yer değiştirme.")

	var partial: Dictionary = _remap.rebind("crouch", _key(KEY_A))
	_rig.check(partial["taken_from"] == ["move_left"] and (partial["given_old_to"] as Array).is_empty() and _remap.get_label("move_left", L.KBM) == "Left", "Başka girdisi olan eylem (Sola Git) yalnızca çakışan tuşu kaybediyor.")

	var blocked: Dictionary = _remap.rebind("roll", _joy(JOY_BUTTON_A))
	_rig.check(blocked["result"] == _remap.Result.WOULD_UNBIND and blocked["blocked_by"] == ["jump"] and _remap.get_label("jump", L.PAD) == "A" and _remap.get_label("roll", L.PAD).is_empty(), "Zıpla'yı kontrolcüde girdisiz bırakacak atama reddediliyor ve nedeni bildiriliyor.")

	var before: String = _remap.get_label("interact", L.KBM)
	var reserved_ok: bool = true
	for event: InputEvent in [_key(KEY_ESCAPE), _key(KEY_P), _joy(JOY_BUTTON_START)]:
		if _remap.rebind("interact", event)["result"] != _remap.Result.RESERVED:
			reserved_ok = false
	_rig.check(reserved_ok and _remap.get_label("interact", L.KBM) == before, "Duraklatma girdileri (ESC, P, START) atanamıyor; atama değişmiyor.")

	var shared: Dictionary = _remap.rebind("throw_secondary", _key(KEY_I))
	_rig.check(shared["result"] == _remap.Result.OK and shared["shared_with"] == ["toggle_inventory"], "Sabit kısayolla (Envanter: I) çakışma kullanıcıya bildiriliyor.")
	var block: Dictionary = _remap.rebind("block", _mouse(MOUSE_BUTTON_RIGHT))
	_rig.check((block["taken_from"] as Array).is_empty() and _remap.get_label("attack_heavy", L.KBM).contains("Sağ Tık"), "Savun ile Ağır Saldırı aynı girdiyi paylaşabiliyor (bağlamları ayrı).")

	var reachable: bool = true
	for action: String in _remap.EDITABLE:
		if InputMap.action_get_events(action).is_empty():
			reachable = false
	_rig.check(reachable, "Tüm atamalardan sonra girdisiz kalan eylem yok.")
	_remap.reset_to_defaults()


## 4. HUD tuş rehberleri güncel atamayı gösterir
func _test_prompts() -> void:
	_icm.current_scheme = _icm.InputScheme.KEYBOARD_MOUSE
	_icm.current_gamepad_type = _icm.GamepadType.KEYBOARD_MOUSE
	var source: String = "[E] al | [F] at | Zıpla: [Space]"
	_rig.check(_icm.format_prompt(source) == source and _icm.get_action_prompt("interact") == "[E]", "Atama yokken ipuçları değişmiyor.")
	_remap.rebind("interact", _key(KEY_F)) # Eşya Fırlat'ın tek tuşu: yer değiştirir
	_remap.rebind("jump", _key(KEY_H))
	_rig.check(_icm.format_prompt(source) == "[F] al | [E] at | Zıpla: [H]", "Klavye ipuçları yer değiştiren tuşları doğru gösteriyor: %s" % _icm.format_prompt(source))
	_rig.check(_icm.get_action_prompt("jump") == "[H]", "Eylem ipucu (get_action_prompt) yeni tuşu veriyor.")

	_icm.current_scheme = _icm.InputScheme.GAMEPAD
	_icm.current_gamepad_type = _icm.GamepadType.XBOX
	_rig.check(_icm.format_prompt("[E] al") == "[X] al", "Kontrolcü ataması yokken varsayılan kontrolcü ipucu korunuyor.")
	_remap.rebind("interact", _joy(JOY_BUTTON_B))
	_rig.check(_icm.format_prompt("[E] al") == "[B] al", "Kontrolcüde yeniden atanan etkileşim ipucu güncelleniyor (Xbox: B).")
	_icm.current_gamepad_type = _icm.GamepadType.PLAYSTATION
	_rig.check(_icm.format_prompt("[E] al") == "[◯] al", "Aynı atama PlayStation etiketiyle gösteriliyor (◯).")
	_icm.current_scheme = _icm.InputScheme.KEYBOARD_MOUSE
	_icm.current_gamepad_type = _icm.GamepadType.KEYBOARD_MOUSE
	_remap.reset_to_defaults()


## 5. Ayarlar kaydedilir, yeniden açılışta yüklenir; varsayılana dönme her şeyi geri alır
func _test_persistence_and_reset() -> void:
	_remap.rebind("jump", _key(KEY_H))
	_remap.rebind("dash", _key(KEY_E))
	var saved: Dictionary = _read_json()
	var bindings: Dictionary = saved.get("input_bindings", {})
	_rig.check(bindings.has("jump") and bindings.has("dash") and bindings.has("interact") and not bindings.has("move_left"), "Yalnızca değişen eylemler kaydediliyor (jump, dash, interact).")
	_rig.check(saved.get("controller_settings", {}).get("vibration_enabled", true) == false, "Ayar dosyasındaki diğer anahtarlar korunuyor.")

	# Yeniden açılış benzetimi: InputMap proje varsayılanına döner, kayıt yeniden uygulanır
	InputMap.load_from_project_settings()
	InputDefaults.ensure_actions()
	_rig.check(_remap.get_label("jump", L.KBM) != "H", "(hazırlık) InputMap proje varsayılanına döndü.")
	_remap.load_bindings()
	_rig.check(_remap.get_label("jump", L.KBM) == "H" and _remap.get_label("dash", L.KBM) == "E" and _remap.get_label("interact", L.KBM) == "Shift", "Kayıtlı atamalar yeniden açılışta geri yükleniyor.")

	_write_json({"input_bindings": {"jump": "bozuk", "dash": [{"t": "yok"}]}})
	InputMap.load_from_project_settings()
	InputDefaults.ensure_actions()
	_remap.load_bindings()
	_rig.check(not InputMap.action_get_events("jump").is_empty() and not InputMap.action_get_events("dash").is_empty(), "Bozuk kayıt eylemleri girdisiz bırakmıyor.")

	_remap.rebind("jump", _key(KEY_H))
	_remap.rebind("dash", _key(KEY_E))
	_remap.rebind("interact", _joy(JOY_BUTTON_B))
	_remap.reset_to_defaults()
	var all_default: bool = true
	for action: String in _remap.EDITABLE:
		if _remap.is_customized(action):
			all_default = false
	_rig.check(all_default and _remap.get_label("jump", L.KBM) == "Space / W / Up" and _remap.get_label("interact", L.KBM) == "E", "Varsayılana dönme tüm düzenlenebilir eylemleri başlangıç girdilerine getiriyor.")
	_rig.check(not _read_json().has("input_bindings"), "Varsayılana dönünce kayıtlı atama kalmıyor.")


## 6. Ayarlar penceresindeki panel: listeleme, dinleme, çakışma açıklaması, iptal ve sıfırlama
func _test_dialog() -> void:
	var settings: Control = (load("res://scenes/ui/settings_dialog.tscn") as PackedScene).instantiate()
	root.add_child(settings)
	await process_frame
	settings.open()
	var open_button: Button = settings.find_child("KeybindOpenButton", true, false) as Button
	var dialog: Control = settings.get_node_or_null("KeybindDialog") as Control
	_rig.check(open_button != null and dialog != null and not dialog.visible, "Ayarlar penceresinde 'Tuş Atamaları' satırı var; panel kapalı başlıyor.")
	if open_button == null or dialog == null:
		settings.queue_free()
		return
	open_button.pressed.emit()
	var jump_kbm: Button = dialog.find_child("Bind_jump_kbm", true, false) as Button
	var jump_pad: Button = dialog.find_child("Bind_jump_pad", true, false) as Button
	var status: Label = dialog.find_child("KeybindStatus", true, false) as Label
	var rows: int = dialog.find_children("Bind_*", "Button", true, false).size()
	_rig.check(dialog.visible and rows == _remap.EDITABLE.size() * 2 and jump_kbm.text == "Space / W / Up" and jump_pad.text == "A", "Panel her eylem için klavye ve kontrolcü girdisini listeliyor (%d düğme)." % rows)

	jump_kbm.pressed.emit()
	_rig.check(dialog.is_listening() and jump_kbm.text == dialog.tr("KEYBIND_LISTENING"), "Girdiye tıklanınca panel yeni girdiyi dinliyor.")
	dialog._input(_joy(JOY_BUTTON_X))
	_rig.check(dialog.is_listening() and status.text == dialog.tr("KEYBIND_MSG_WRONG_DEVICE_KBM"), "Yanlış cihazdan gelen girdi atanmıyor, nedeni yazıyor.")
	dialog._input(_key(KEY_P))
	_rig.check(dialog.is_listening() and status.text.contains("P") and _remap.get_label("jump", L.KBM) == "Space / W / Up", "Ayrılmış tuş (P) reddediliyor, dinleme sürüyor.")
	dialog._input(_key(KEY_E))
	_rig.check(not dialog.is_listening() and jump_kbm.text == "E" and status.text.contains("Etkileşim"), "Çakışan tuş atanınca durum satırı etkilenen eylemi açıklıyor: %s" % status.text)

	jump_pad.pressed.emit()
	dialog._input(_key(KEY_ESCAPE))
	_rig.check(not dialog.is_listening() and jump_pad.text == "A" and status.text == dialog.tr("KEYBIND_MSG_CANCELLED"), "ESC dinlemeyi iptal ediyor; atama değişmiyor.")
	jump_pad.pressed.emit()
	var stick: InputEventJoypadMotion = InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 1.0
	dialog._input(stick)
	_rig.check(dialog.is_listening() and jump_pad.text == dialog.tr("KEYBIND_LISTENING"), "Dinlerken sol çubuğun oynaması atama sayılmıyor.")
	dialog._input(_joy(JOY_BUTTON_START))
	_rig.check(not dialog.is_listening() and jump_pad.text == "A", "Kontrolcüde START dinlemeyi iptal ediyor (klavyesiz kullanım).")

	(dialog.find_child("KeybindResetButton", true, false) as Button).pressed.emit()
	_rig.check(jump_kbm.text == "Space / W / Up" and not _remap.is_customized("interact"), "'Varsayılana Dön' düğmesi atamaları ve etiketleri geri getiriyor.")
	settings.hide()
	_rig.check(not dialog.visible, "Ayarlar kapanınca panel de kapanıyor.")
	settings.queue_free()


func _key(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	return event


func _joy(button: JoyButton) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	return event


func _mouse(button: MouseButton) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	return event


func _write_json(data: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(TEST_SETTINGS, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _read_json() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_SETTINGS))
	return parsed if parsed is Dictionary else {}
