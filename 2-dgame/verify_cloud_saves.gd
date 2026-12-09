extends SceneTree

## res://verify_cloud_saves.gd
## Story 2D-108: Steam Auto-Cloud kayıt eşitlemesi — çakışma koruması, oyuncu seçimi, bulut kapalıyken
## yerel kayıt ve işletim sistemleri arası kayıt uyumluluğu. Steam istemcisi gerektirmez: bulutun
## yaptığı iş (yuva dosyasını başka cihazın sürümüyle değiştirmek/silmek) dosya düzeyinde taklit edilir.
## Gerçek kayıt yuvalarına dokunmaz; her şey user://verify_cloud/ altında.
## Çalıştırma: godot --headless --path . --script res://verify_cloud_saves.gd

const Guard = preload("res://scripts/components/cloud_save_guard.gd")
const Prompt = preload("res://scripts/ui/cloud_conflict_prompt.gd")
const TEST_DIR: String = "user://verify_cloud"

var _failed: bool = false


## Yolları test klasörüne yönlendirilmiş SaveManager (gerçek yuvalar ve ayarlar korunur)
class TestSaveManager extends "res://scripts/autoloads/save_manager.gd":
	func _get_save_path(slot: int) -> String:
		return "user://verify_cloud/savegame_slot_%d.json" % slot

	func _get_backup_path(slot: int) -> String:
		return "user://verify_cloud/savegame_slot_%d_backup.json" % slot

	func _get_temp_path(slot: int) -> String:
		return "user://verify_cloud/savegame_slot_%d_tmp.json" % slot

	func save_settings() -> void:
		pass

	func load_settings() -> void:
		pass


## Çakışma penceresi için sahte SaveManager
class FakeSaveManager extends Node:
	var pending: Array[Dictionary] = []
	var resolved: Array = []

	func get_cloud_conflicts() -> Array[Dictionary]:
		return pending.duplicate(true)

	func resolve_cloud_conflict(slot: int, keep_device: bool) -> bool:
		resolved.append([slot, keep_device])
		return true

	func get_friendly_stage_name(path: String) -> String:
		return "Bölüm(%s)" % path.get_file()


func _initialize() -> void:
	print("--- STEAM AUTO-CLOUD KAYIT TESTI BASLADI (2D-108) ---")
	_clean()
	_test_classification()
	_test_guard_flow()
	await _test_save_manager()
	_test_cross_platform()
	await _test_prompt()
	_clean()
	print("--- SONUC: %s ---" % ("BASARISIZ" if _failed else "BASARILI"))
	quit(1 if _failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		_failed = true
		push_error("FAIL: " + label)
		print("FAIL: " + label)


func _clean() -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null or not dir.dir_exists("verify_cloud"):
		return
	for sub: String in ["verify_cloud/device", "verify_cloud"]:
		var d: DirAccess = DirAccess.open("user://" + sub)
		if d == null:
			continue
		for file: String in d.get_files():
			d.remove(file)
	dir.remove("verify_cloud/device")
	dir.remove("verify_cloud")


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _save_text(id: String, history: Array, stage: String = "res://scenes/levels/vlad/stage_1_camp.tscn") -> String:
	return JSON.stringify({"save_id": id, "save_history": history, "timestamp": "2026-12-09T10:00:00",
		"stage_data": {"current_stage_path": stage}}, "\t")


func _test_classification() -> void:
	var a: Dictionary = {"save_id": "a", "save_history": []}
	var b: Dictionary = {"save_id": "b", "save_history": ["a"]}
	var c: Dictionary = {"save_id": "c", "save_history": ["a"]}
	_check(Guard.classify(a, a, true, true) == Guard.STATE_IN_SYNC, "Aynı kayıt eşit sayılır")
	_check(Guard.classify(b, a, true, false) == Guard.STATE_CLOUD_NEWER, "Buluttaki kayıt cihazdakinin devamıysa yeni sayılır")
	_check(Guard.classify(a, b, true, false) == Guard.STATE_CLOUD_OLDER, "Buluttaki kayıt cihazdakinin atasıysa eski sayılır")
	_check(Guard.classify(c, b, true, false) == Guard.STATE_DIVERGED, "Ortak atadan ayrılan kayıtlar ayrık sayılır")
	_check(Guard.classify({}, b, false, false) == Guard.STATE_CLOUD_DELETED, "Bulutta silinen yuva tespit edilir")
	_check(Guard.classify({}, b, true, false) == Guard.STATE_DIVERGED, "Okunamayan (bozuk) bulut dosyası çakışma sayılır")


func _test_guard_flow() -> void:
	var guard: Guard = Guard.new()
	guard.device_dir = TEST_DIR.path_join("device")
	var primary: String = TEST_DIR.path_join("slot_1.json")
	var text_a: String = _save_text("a", [])
	var text_b: String = _save_text("b", ["a"], "res://scenes/levels/vlad/stage_2_castle_dungeon.tscn")
	var text_c: String = _save_text("c", ["a"])

	_write(primary, text_a)
	_check(guard.check_slot(1, primary) == Guard.STATE_NO_DEVICE_COPY and guard.conflicts.is_empty(), "Cihaz kopyası yoksa (ilk açılış / yeni cihaz) buluttaki kayıt sorgusuz kullanılır")
	_check(guard.record_device_copy(1, text_a).is_empty() and _read(guard.device_copy_path(1)) == text_a, "Kayıttan sonra cihaz kopyası yazılır")
	_check(guard.check_slot(1, primary) == Guard.STATE_IN_SYNC, "Değişmemiş yuva eşit")

	_write(primary, text_b) # başka cihazda ilerlenip buluttan indi
	_check(guard.check_slot(1, primary) == Guard.STATE_CLOUD_NEWER and guard.conflicts.is_empty(), "Başka cihazdaki yeni ilerleme çakışmasız kabul edilir")
	_check(_read(guard.device_copy_path(1)) == text_b, "Kabul edilen bulut kaydı cihaz kopyası olur")

	_write(primary, text_a) # bulut eski bir kaydı geri getirdi
	_check(guard.check_slot(1, primary) == Guard.STATE_CLOUD_OLDER and guard.conflicts.size() == 1, "Eski bulut kaydı yeni yerel ilerlemeyi ezerse çakışma çıkar")
	_check(_read(primary) == text_a and _read(guard.device_copy_path(1)) == text_b, "Çakışma tespitinde hiçbir dosya değiştirilmez")
	var conflict: Dictionary = guard.conflicts[0]
	_check(str(conflict["device"]["stage_path"]).ends_with("stage_2_castle_dungeon.tscn") and bool(conflict["cloud"]["valid"]), "Çakışma özeti iki sürümü de tanıtır")
	_check(guard.resolve(1, primary, true).is_empty(), "Bu cihazdaki sürüm seçilebilir")
	_check(_read(primary) == text_b and _read(guard.discarded_path(1)) == text_a and guard.conflicts.is_empty(), "Seçilen sürüm yuvaya yazılır, seçilmeyen silinmez (discarded)")
	_check(guard.check_slot(1, primary) == Guard.STATE_IN_SYNC, "Çözümden sonra yuva eşit")

	_write(primary, text_c) # iki cihaz aynı atadan ayrı ilerledi
	_check(guard.check_slot(1, primary) == Guard.STATE_DIVERGED, "Ayrık ilerleme çakışma sayılır")
	_check(guard.resolve(1, primary, false).is_empty() and _read(primary) == text_c, "Buluttaki sürüm seçilebilir")
	_check(_read(guard.device_copy_path(1)) == text_c and _read(guard.discarded_path(1)) == text_b, "Bulut seçilince cihazdaki sürüm discarded olarak saklanır")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(primary)) # başka cihazda silindi
	_check(guard.check_slot(1, primary) == Guard.STATE_CLOUD_DELETED, "Bulutta silinen yuva çakışma sayılır")
	_check(guard.resolve(1, primary, true).is_empty() and _read(primary) == text_c, "Silinmiş yuva bu cihazdaki kopyadan geri getirilebilir")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(primary))
	guard.check_slot(1, primary)
	_check(guard.resolve(1, primary, false).is_empty() and not FileAccess.file_exists(guard.device_copy_path(1)), "Silmeyi kabul etmek cihaz kopyasını kaldırır")
	_check(_read(guard.discarded_path(1)) == text_c, "Silme kabul edilse de son yerel kayıt discarded olarak kalır")
	_check(guard.check_slot(1, primary) == Guard.STATE_NO_DEVICE_COPY, "Silme kabulünden sonra yuva boş kabul edilir")


func _test_save_manager() -> void:
	var mgr: TestSaveManager = TestSaveManager.new()
	mgr.name = "CloudTestSaveManager"
	root.add_child(mgr)
	await process_frame
	mgr.cloud_guard_enabled = true
	mgr.cloud_guard.device_dir = TEST_DIR.path_join("device")
	var slot_path: String = mgr._get_save_path(1)

	_check(mgr.save_game(1), "Bulut kapalıyken (Steam yok) yerel kayıt çalışır")
	var first: Dictionary = Guard.read_save(slot_path)
	var first_text: String = _read(slot_path)
	_check(not str(first.get("save_id", "")).is_empty() and int(first.get("saved_at_unix", 0)) > 0, "Kayıt soy kimliği ve saat diliminden bağımsız zaman taşır")
	_check(_read(mgr.cloud_guard.device_copy_path(1)) == first_text, "SaveManager her kayıttan sonra cihaz kopyası tutar")
	_check(mgr.load_game(1), "Soy alanlarıyla kayıt bütünlük doğrulamasından geçer")

	_check(mgr.save_game(1), "İkinci kayıt yazılır")
	var second: Dictionary = Guard.read_save(slot_path)
	_check((second.get("save_history", []) as Array).has(first["save_id"]), "Yeni kayıt öncekinin kimliğini soy kaydında taşır")

	_write(slot_path, first_text) # bulut eski kaydı indirdi
	var found: Array[Dictionary] = mgr.check_cloud_saves()
	_check(found.size() == 1 and found[0]["state"] == Guard.STATE_CLOUD_OLDER, "Açılış denetimi eski bulut kaydını yakalar")
	_check(mgr.get_cloud_conflicts().size() == 1, "Çakışma oyuncuya sunulmak üzere bekler")
	_check(mgr.resolve_cloud_conflict(1, true) and Guard.read_save(slot_path).get("save_id") == second["save_id"], "Oyuncu seçimiyle yerel ilerleme geri gelir")
	_check(mgr.load_game(1) and mgr.get_cloud_conflicts().is_empty(), "Çözülen yuva yüklenir")

	_check(mgr.delete_save(1) and not FileAccess.file_exists(mgr.cloud_guard.device_copy_path(1)), "Oyuncunun kendi silmesi cihaz kopyasını da kaldırır")
	_check(mgr.check_cloud_saves().is_empty(), "Kendi silinen yuva çakışma sayılmaz")
	mgr.queue_free()
	await process_frame


func _test_cross_platform() -> void:
	var mgr: TestSaveManager = TestSaveManager.new()
	root.add_child(mgr)
	mgr.cloud_guard_enabled = false
	var slot_path: String = mgr._get_save_path(2)
	mgr.save_game(2)
	var text: String = _read(slot_path)
	var user_dir: String = ProjectSettings.globalize_path("user://")
	_check(not text.contains(user_dir) and not text.contains(":\\") and not text.contains("/home/") and not text.contains("/Users/"), "Kayıt mutlak dosya yolu içermez (yalnızca res:// yolları)")
	_check(mgr.SAVE_PATH_TEMPLATE.begins_with("user://") and not mgr.SAVE_PATH_TEMPLATE.contains("\\"), "Yuva dosya adı her işletim sisteminde aynı (user:// göreli)")

	var data: Dictionary = Guard.read_save(slot_path)
	var reordered: Dictionary = {}
	var keys: Array = data.keys()
	keys.reverse()
	for key: Variant in keys:
		reordered[key] = data[key]
	_check(mgr._calculate_checksum(reordered) == str(data["checksum"]), "Bütünlük özeti anahtar sırasından bağımsız")

	_write(slot_path, text.replace("\n", "\r\n")) # Windows satır sonlarıyla gelen dosya
	_check(mgr.load_game(2), "CRLF satır sonlu kayıt başka işletim sisteminde yüklenir")
	_write(slot_path, text.replace("\t", "  "))
	_check(mgr.load_game(2), "Farklı girintili (yeniden biçimlenmiş) kayıt yüklenir")
	mgr.delete_save(2)
	mgr.queue_free()


func _test_prompt() -> void:
	var fake: FakeSaveManager = FakeSaveManager.new()
	root.add_child(fake)
	var host: Control = Control.new()
	root.add_child(host)
	var prompt: Prompt = Prompt.new()
	host.add_child(prompt)
	_check(not prompt.start(fake, host), "Çakışma yoksa pencere açılmaz")

	fake.pending = [
		{"slot": 1, "state": Guard.STATE_CLOUD_OLDER, "cloud": {"valid": true, "timestamp": "2026-12-01T09:00:00", "play_time": 600.0, "stage_path": "res://a.tscn"},
			"device": {"valid": true, "timestamp": "2026-12-08T21:30:00", "play_time": 5400.0, "stage_path": "res://b.tscn"}},
		{"slot": 3, "state": Guard.STATE_CLOUD_DELETED, "cloud": {}, "device": {"valid": true, "timestamp": "2026-12-08T21:30:00", "play_time": 60.0, "stage_path": ""}},
	]
	var finished: Array[bool] = [false]
	prompt.finished.connect(func() -> void: finished[0] = true)
	_check(prompt.start(fake, host) and prompt.is_open(), "Çakışma varsa ana menüde seçim penceresi açılır")
	_check(tr("CLOUD_CONFLICT_TITLE") != "CLOUD_CONFLICT_TITLE", "Çakışma metinleri çeviri tablosunda")
	var dialog: Node = prompt._dialog
	_check(not dialog.is_processing_unhandled_input(), "Pencere Esc ile seçimsiz kapatılamaz")
	var message: String = dialog.message_label.text
	_check(message.contains("b.tscn") and message.contains("a.tscn") and message.contains("1:30"), "Mesaj iki sürümün bölümünü ve oynama süresini gösterir")
	dialog._on_confirm_pressed()
	await process_frame
	_check(fake.resolved.size() == 1 and fake.resolved[0] == [1, true] and prompt.is_open(), "Bu cihaz seçimi iletilir, sıradaki çakışma gösterilir")
	_check(dialog.message_label.text.contains(tr("CLOUD_CONFLICT_NO_SAVE")), "Silinmiş yuvada bulut tarafı 'kayıt yok' gösterilir")
	dialog._on_cancel_pressed()
	await process_frame
	_check(fake.resolved.size() == 2 and fake.resolved[1] == [3, false] and finished[0] and not prompt.is_open(), "Bulut seçimi iletilir, tüm çakışmalar bitince pencere kapanır")
	host.queue_free()
	fake.queue_free()
	await process_frame
