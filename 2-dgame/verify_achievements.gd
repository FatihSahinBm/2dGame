extends SceneTree

## res://verify_achievements.gd
## Story 2D-107: Steam başarımları ve istatistik senkronizasyonu.
## Steam istemcisi gerektirmez: Steam tarafı sahte bir API ile, oyun bağlantısı gerçek autoload'larla sınanır.
## Çalıştırma: godot --headless --path . --script res://verify_achievements.gd

const SERVICE: GDScript = preload("res://scripts/autoloads/achievement_service.gd")
const Rules = preload("res://scripts/components/achievement_rules.gd")
const Store = preload("res://scripts/components/achievement_store.gd")
const STORE_TEST_PATH: String = "user://verify_achievements_store.json"

var _failed: bool = false


## GodotSteam'in başarım/istatistik yüzeyini taklit eder
class FakeSteam extends RefCounted:
	signal user_stats_stored(game_id: int, result: int)
	var known: Array = [] # panelde tanımlı API adları (boşsa hepsi tanımlı)
	var achieved: Array = [] # Steam'de zaten açık olanlar
	var store_ok: bool = true
	var set_calls: Array[String] = []
	var stat_calls: Dictionary = {}
	var progress_calls: Array[String] = []
	var store_calls: int = 0

	func _known(name: String) -> bool:
		return known.is_empty() or known.has(name)

	func getAchievement(name: String) -> Dictionary:
		return {"ret": _known(name), "achieved": achieved.has(name)}

	func setAchievement(name: String) -> bool:
		set_calls.append(name)
		return _known(name)

	func setStatInt(name: String, value: int) -> bool:
		stat_calls[name] = value
		return true

	func storeStats() -> bool:
		store_calls += 1
		return store_ok

	func indicateAchievementProgress(name: String, current: int, maximum: int) -> bool:
		progress_calls.append("%s:%d/%d" % [name, current, maximum])
		return true


func _initialize() -> void:
	await process_frame
	print("\n=== TEST: Steam Başarımları (2D-107) ===")
	_test_table()
	_test_rules()
	_test_installed_api()
	await _test_local_unlock_without_steam()
	_test_steam_sync()
	_test_steam_errors()
	_test_stats_and_progress()
	_test_store()
	await _test_game_wiring()
	if _failed:
		printerr("SONUÇ: BAŞARIM TESTİ BAŞARISIZ")
		quit(1)
	else:
		print("SONUÇ: BAŞARIM TESTİ BAŞARILI")
		quit(0)


func _new_service(snapshot: Dictionary, api: Object = null) -> Node:
	var service: Node = SERVICE.new()
	service._snapshot_override = func() -> Dictionary: return snapshot
	service._api_override = api
	root.add_child(service) # Başsız: diske yazmaz
	return service


## 1. Tek eşleme tablosu: geçerli, adlar benzersiz, koşullar oyundaki gerçek kimliklere karşılık geliyor
func _test_table() -> void:
	var table: Dictionary = Rules.load_table(SERVICE.TABLE_PATH)
	var achievements: Array = table["achievements"]
	_check((table["errors"] as Array).is_empty(), "Başarım tablosu geçerli (hata: %s)." % str(table["errors"]))
	_check(achievements.size() == 19 and (table["stats"] as Array).size() == 5, "Tabloda 19 başarım ve 5 istatistik var.")
	var complete: bool = true
	for entry: Dictionary in achievements:
		for key: String in ["name", "name_en", "desc", "desc_en", "hidden"]:
			complete = complete and entry.has(key)
	_check(complete, "Her başarımın Steamworks paneli için tr/en adı, açıklaması ve gizlilik bayrağı var.")
	var code: String = _read_all_scripts("res://scripts")
	var missing: Array[String] = []
	for entry: Dictionary in achievements:
		for condition: Dictionary in entry["conditions"]:
			var kind: String = condition["type"]
			if kind == "boss_defeated" and not code.contains('record_boss_defeated("%s")' % condition["id"]):
				missing.append(condition["id"])
			elif kind == "chapter_completed" and not code.contains('complete_chapter("%s")' % condition["id"]):
				missing.append(condition["id"])
	_check(missing.is_empty(), "Tablodaki boss ve bölüm kimlikleri oyun kodunda gerçekten kaydediliyor (eksik: %s)." % str(missing))
	var bosses_in_code: Array[String] = []
	var regex: RegEx = RegEx.create_from_string('record_boss_defeated\\("([a-z_]+)"\\)')
	for result: RegExMatch in regex.search_all(code):
		bosses_in_code.append(result.get_string(1))
	var uncovered: Array[String] = []
	for boss: String in bosses_in_code:
		if not JSON.stringify(achievements).contains('"id":"%s"' % boss):
			uncovered.append(boss)
	_check(bosses_in_code.size() >= 6 and uncovered.is_empty(), "Oyundaki her boss (%d) için bir başarım var (eksik: %s)." % [bosses_in_code.size(), str(uncovered)])
	var bad: Array[String] = Rules.validate([{"api_name": "ach_lower", "conditions": [{"type": "boss_defeated", "id": "x"}]}, {"api_name": "ACH_A", "conditions": [{"type": "nope"}]}, {"api_name": "ACH_A", "conditions": []}], [{"api_name": "STAT_X", "source": "nope"}])
	_check(bad.size() == 5, "Doğrulama hatalı adı, tekrarı, bilinmeyen koşulu, koşulsuz başarımı ve bilinmeyen kaynağı yakalıyor (%d)." % bad.size())


## 2. Koşul değerlendirme kuralları
func _test_rules() -> void:
	var ending: Dictionary = {"conditions": [{"type": "chapter_completed", "id": "chapter_5"}, {"type": "ending", "id": "redemption"}]}
	_check(not Rules.is_met(ending, {"chapters_completed": ["chapter_5"], "ending": "god_king"}) and not Rules.is_met(ending, {"ending": "redemption"}) and Rules.is_met(ending, {"chapters_completed": ["chapter_5"], "ending": "redemption"}), "Çok koşullu başarım yalnızca TÜM koşullar sağlanınca açılıyor.")
	_check(Rules.is_met({"conditions": [{"type": "boss_defeated", "id": "trex"}]}, {"bosses_defeated": ["trex"]}) and not Rules.is_met({"conditions": [{"type": "boss_defeated", "id": "trex"}]}, {}), "Boss koşulu yalnızca o boss yenilince sağlanıyor.")
	_check(Rules.is_met({"conditions": [{"type": "flag", "id": "commander_rescued"}]}, {"flags": {"commander_rescued": true}}) and not Rules.is_met({"conditions": [{"type": "flag", "id": "commander_rescued"}]}, {"flags": {}}), "Hikâye bayrağı koşulu çalışıyor.")
	var untainted: Dictionary = {"conditions": [{"type": "at_most", "stat": "corruption", "value": 0}]}
	_check(Rules.is_met(untainted, {"corruption": 0}) and not Rules.is_met(untainted, {"corruption": 1}) and Rules.is_met({"conditions": [{"type": "at_least", "stat": "heart_pieces", "value": 5}]}, {"heart_pieces": 5}), "Sayısal eşik koşulları (en az / en çok) doğru.")
	var codex: Dictionary = {"conditions": [], "progress": {"stat": "codex_percent", "max": 50, "step": 10}}
	_check(Rules.progress_of(codex, {"codex_percent": 37}) == Vector2i(30, 50) and Rules.progress_of({"conditions": []}, {}) == Vector2i(-1, -1), "İlerleme adıma yuvarlanıyor (37 -> 30/50); ilerlemesiz başarımda yok.")
	_check(Rules.completion_percent(0, 19) == 0 and Rules.completion_percent(18, 19) == 94 and Rules.completion_percent(19, 19) == 100, "Tamamlanma yüzdesi aşağı yuvarlanıyor; %100 yalnızca hepsi açıkken.")


## 3. Kurulu GodotSteam sürümünde kullanılan çağrılar
func _test_installed_api() -> void:
	if not ClassDB.class_exists("Steam"):
		_check(false, "GodotSteam eklentisi yüklü değil.")
		return
	var methods: Dictionary = {}
	for method: Dictionary in ClassDB.class_get_method_list("Steam", true):
		methods[method["name"]] = method
	var ok: bool = true
	for name: String in ["setAchievement", "getAchievement", "setStatInt", "storeStats", "indicateAchievementProgress"]:
		ok = ok and methods.has(name)
	ok = ok and methods["setAchievement"]["return"]["type"] == TYPE_BOOL and methods["storeStats"]["return"]["type"] == TYPE_BOOL and methods["getAchievement"]["return"]["type"] == TYPE_DICTIONARY
	var stored_args: Array = []
	for sig: Dictionary in ClassDB.class_get_signal_list("Steam", true):
		if sig["name"] == "user_stats_stored":
			stored_args = sig["args"]
	_check(ok and stored_args.size() == 2, "Servisin kullandığı başarım/istatistik çağrıları ve user_stats_stored sinyali kurulu sürümde var.")


## 4. Steam yokken: başarım yerelde açılır, oyun akışı etkilenmez
func _test_local_unlock_without_steam() -> void:
	var snapshot: Dictionary = {}
	var service: Node = _new_service(snapshot)
	await process_frame
	service.evaluate()
	_check(service.store.unlocked.is_empty(), "Koşul yokken hiçbir başarım açılmıyor (varsayılan durum).")
	var events: Array = []
	service.achievement_unlocked.connect(func(api_name: String) -> void: events.append(api_name))
	snapshot["bosses_defeated"] = ["trex"]
	snapshot["chapters_completed"] = ["chapter_1"]
	service.request_evaluation()
	await process_frame
	_check(events == ["ACH_BOSS_TREX", "ACH_CHAPTER_1"] and not service.is_synced("ACH_BOSS_TREX"), "Steam yokken başarım yerelde açılıyor ve 'bekliyor' kalıyor.")
	service.evaluate()
	_check(events.size() == 2 and not service.unlock("ACH_BOSS_TREX") and not service.unlock("ACH_UNKNOWN"), "Aynı başarım iki kez açılmıyor; tabloda olmayan ad açılmıyor.")
	_check(service.get_error_log().is_empty() and service.get_completion_percent() == 10, "Steam'in olmaması hata sayılmıyor; ilerleme %10 (2/19).")
	service.free()


## 5. Steam hazır olunca bekleyenler gönderiliyor ve onaylanınca işaretleniyor
func _test_steam_sync() -> void:
	var snapshot: Dictionary = {"bosses_defeated": ["trex"]}
	var fake: FakeSteam = FakeSteam.new()
	fake.achieved = ["ACH_CHAPTER_1"] # başka bir cihazda açılmış
	var service: Node = _new_service(snapshot)
	service.evaluate()
	service._api_override = fake
	service.on_steam_ready(true)
	_check(fake.set_calls == ["ACH_BOSS_TREX"] and fake.store_calls == 1, "Steam hazır olunca bekleyen başarım setAchievement + storeStats ile gönderiliyor.")
	_check(service.is_unlocked("ACH_CHAPTER_1") and service.is_synced("ACH_CHAPTER_1"), "Steam'de zaten açık olan başarım yerele alınıyor.")
	_check(not service.is_synced("ACH_BOSS_TREX"), "Steam onayı gelmeden başarım gönderildi sayılmıyor.")
	fake.user_stats_stored.emit(480, SERVICE.STEAM_RESULT_OK)
	_check(service.is_synced("ACH_BOSS_TREX"), "user_stats_stored (sonuç OK) gelince başarım Steam'e ulaşmış sayılıyor.")
	snapshot["bosses_defeated"] = ["trex", "vlad"]
	service.evaluate()
	_check(fake.set_calls.has("ACH_BOSS_VLAD") and service._store_requested, "Steam açıkken yeni başarım hemen gönderiliyor (storeStats sıradaki karede).")
	service.free()


## 6. Steam hataları: oyun sürer, hata kaydı oluşur, başarım sonra yeniden denenir
func _test_steam_errors() -> void:
	var snapshot: Dictionary = {"bosses_defeated": ["trex", "vlad"]}
	var fake: FakeSteam = FakeSteam.new()
	fake.known = ["ACH_BOSS_TREX"] # ACH_BOSS_VLAD panelde tanımlı değil
	var service: Node = _new_service(snapshot, fake)
	service.on_steam_ready(true)
	service.evaluate()
	var log_text: String = "\n".join(service.get_error_log())
	_check(log_text.contains("Steamworks'te tanımlı değil: ACH_BOSS_VLAD") and log_text.contains("setAchievement başarısız: ACH_BOSS_VLAD"), "Panelde olmayan API adı açılışta ve gönderimde hata kaydına düşüyor.")
	_check(service.is_unlocked("ACH_BOSS_VLAD") and not service.is_synced("ACH_BOSS_VLAD"), "Gönderilemeyen başarım yerelde açık ve bekliyor kalıyor.")
	fake.store_ok = false
	service.flush()
	_check(service._awaiting_store.is_empty() and log_text.length() < "\n".join(service.get_error_log()).length(), "storeStats başarısız olunca hata kaydı oluşuyor ve bekleyenler yeniden denenecek.")
	fake.store_ok = true
	fake.known = []
	var before: int = fake.set_calls.size()
	service.flush()
	fake.user_stats_stored.emit(480, SERVICE.STEAM_RESULT_OK)
	_check(fake.set_calls.size() > before and service.is_synced("ACH_BOSS_VLAD") and service.is_synced("ACH_BOSS_TREX"), "Yeniden denemede bekleyen başarımlar gönderiliyor.")
	fake.user_stats_stored.emit(480, 2)
	_check("\n".join(service.get_error_log()).contains("sonuç 2"), "Steam'in başarısız kayıt sonucu hata kaydına yazılıyor.")
	service.free()


## 7. İstatistikler yalnızca artar; ilerleme bildirimi tekrar etmez
func _test_stats_and_progress() -> void:
	var snapshot: Dictionary = {"bosses_defeated": ["trex", "vlad"], "heart_pieces": 1, "codex_percent": 12, "chapters_completed": []}
	var fake: FakeSteam = FakeSteam.new()
	var service: Node = _new_service(snapshot, fake)
	service.evaluate()
	service.flush()
	_check(fake.stat_calls.get("STAT_BOSSES_DEFEATED") == 2 and fake.stat_calls.get("STAT_HEART_PIECES") == 1 and fake.store_calls == 1, "İstatistikler setStatInt ile mutlak değer olarak gönderiliyor.")
	snapshot["bosses_defeated"] = ["trex"] # başka bir kayıt yuvası yüklendi
	service.evaluate()
	_check(service.get_stat_value("STAT_BOSSES_DEFEATED") == 2 and not service._stats_dirty, "Daha düşük değer istatistiği geri götürmüyor (yalnızca artar).")
	_check(fake.progress_calls.is_empty(), "Oturumun ilk değeri taban; açılışta ilerleme bildirimi çıkmıyor.")
	snapshot["heart_pieces"] = 2
	snapshot["codex_percent"] = 19
	service.evaluate()
	_check(fake.progress_calls == ["ACH_HEART_COMPLETE:2/5"], "Kalp parçası artınca ilerleme bildiriliyor; kodeks bir sonraki %10 adımına varmadan bildirilmiyor.")
	snapshot["codex_percent"] = 21
	service.evaluate()
	service.evaluate()
	_check(fake.progress_calls.size() == 3 and fake.progress_calls.has("ACH_CODEX_HALF:20/50") and fake.progress_calls.has("ACH_CODEX_COMPLETE:20/100"), "Kodeks %20 adımında bir kez bildiriliyor (tekrar yok).")
	service.free()


## 8. Yerel kayıt: başarımlar ve bekleyenler oyun yeniden açılınca korunur
func _test_store() -> void:
	var store: Store = Store.new()
	store.path = STORE_TEST_PATH
	store.unlocked = {"ACH_BOSS_TREX": 100, "ACH_CHAPTER_1": 200}
	store.synced = {"ACH_CHAPTER_1": true}
	store.stats_best = {"STAT_BOSSES_DEFEATED": 3}
	var save_error: String = store.save_to_disk()
	var loaded: Store = Store.new()
	loaded.path = STORE_TEST_PATH
	var load_error: String = loaded.load_from_disk()
	_check(save_error.is_empty() and load_error.is_empty() and loaded.unlocked.size() == 2 and loaded.synced.has("ACH_CHAPTER_1") and int(loaded.stats_best["STAT_BOSSES_DEFEATED"]) == 3, "Yerel kayıt yazılıp okunuyor.")
	_check(loaded.pending_achievements({}) == ["ACH_BOSS_TREX"], "Steam'e ulaşmamış başarım yeniden açılışta 'bekliyor' olarak duruyor.")
	var file: FileAccess = FileAccess.open(STORE_TEST_PATH, FileAccess.WRITE)
	file.store_string("{bozuk")
	file.close()
	var broken: Store = Store.new()
	broken.path = STORE_TEST_PATH
	_check(not broken.load_from_disk().is_empty() and broken.unlocked.is_empty(), "Bozuk kayıt dosyası oyunu durdurmuyor; hata döner, boş başlanır.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE_TEST_PATH))


## 9. Gerçek oyun olayları otomatik yüklenen servise ulaşıyor
func _test_game_wiring() -> void:
	var service: Node = root.get_node_or_null("AchievementService")
	var game_state: Node = root.get_node_or_null("GameState")
	var play_stats: Node = root.get_node_or_null("PlayStats")
	_check(service != null and game_state != null and play_stats != null, "AchievementService otomatik yükleniyor.")
	if service == null or game_state == null or play_stats == null:
		return
	await process_frame
	_check(service.store.unlocked.is_empty() and not service.store.enabled, "Açılışta varsayılan durumla hiçbir başarım açılmıyor; başsız çalışmada diske yazılmıyor.")
	play_stats.record_boss_defeated("trex")
	game_state.complete_chapter("chapter_1")
	game_state.is_commander_rescued = true
	game_state.register_ally_sacrifice("janissary")
	await process_frame
	await process_frame
	_check(service.is_unlocked("ACH_BOSS_TREX") and service.is_unlocked("ACH_CHAPTER_1") and service.is_unlocked("ACH_COMMANDER_RESCUED") and service.is_unlocked("ACH_FIRST_SACRIFICE"), "Boss yenme, bölüm bitirme, komutanı kurtarma ve kurban olayları başarımı açıyor.")
	game_state.complete_chapter("chapter_5")
	await process_frame
	_check(not service.is_unlocked("ACH_ENDING_REDEMPTION") and not service.is_unlocked("ACH_UNTAINTED"), "Son kaydedilmeden son başarımı açılmıyor; yozlaşma varken 'Lekesiz Ruh' açılmıyor.")
	game_state.record_ending()
	await process_frame
	_check(service.is_unlocked("ACH_ENDING_GOD_KING") == (game_state.get_ending_alignment() == "god_king") and service.is_unlocked("ACH_CHAPTER_5"), "Son kaydedilince yalnızca gerçekleşen sonun başarımı açılıyor.")
	_check(service.get_stat_value("STAT_ALLIES_SACRIFICED") == 1 and service.get_stat_value("STAT_CHAPTERS_COMPLETED") == 2, "İstatistikler oyun durumundan güncelleniyor.")
	game_state.reset_state()
	play_stats.reset()


func _read_all_scripts(dir_path: String) -> String:
	var text: String = ""
	for file_name: String in DirAccess.get_files_at(dir_path):
		if file_name.ends_with(".gd"):
			text += FileAccess.get_file_as_string(dir_path.path_join(file_name))
	for sub: String in DirAccess.get_directories_at(dir_path):
		text += _read_all_scripts(dir_path.path_join(sub))
	return text


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_failed = true
		printerr("FAIL: " + message)
