extends Node

## res://scripts/autoloads/achievement_service.gd
## Story 2D-107: başarım açma ve istatistik gönderiminin tek merkezi.
##
## Akış: oyun olayları (boss, bölüm, son, kalp parçası, kodeks, kurban, hikâye bayrağı) bir
## değerlendirme ister → koşullar data/steam/achievements.json tablosuna göre bir anlık görüntüye
## karşı sınanır (achievement_rules.gd) → sağlanan başarım YERELDE açılır ve kaydedilir
## (achievement_store.gd) → Steam hazırsa setAchievement + storeStats ile gönderilir.
## Hata kuralı: Steam yoksa, API adı panelde tanımlı değilse veya gönderim başarısız olursa oyun
## akışı etkilenmez; başarım yerelde "bekliyor" kalır, sonraki fırsatta yeniden denenir ve hata
## "[Başarım]" önekiyle bir kez uyarı olarak yazılır (get_error_log() ile de okunur).

signal achievement_unlocked(api_name: String)

const Rules = preload("res://scripts/components/achievement_rules.gd")
const Store = preload("res://scripts/components/achievement_store.gd")
const TABLE_PATH: String = "res://data/steam/achievements.json"
const STEAM_RESULT_OK: int = 1 # EResult k_EResultOK
const RETRY_INTERVAL: float = 60.0 # bekleyen gönderimler için yeniden deneme aralığı
const STATS_STORE_INTERVAL: float = 30.0 # istatistikler en sık bu aralıkla saklanır
const MAX_LOG: int = 50
const SOURCES: Dictionary = {
	"/root/GameState": ["progress_changed", "ally_betrayed", "corruption_changed"],
	"/root/PlayStats": ["stats_changed"],
	"/root/CodexManager": ["entry_unlocked"],
	"/root/SaveManager": ["game_loaded"],
}

var table_path: String = TABLE_PATH
var definitions: Array = []
var stat_definitions: Array = []
var table_errors: Array[String] = []
var store: Store = Store.new()

var _awaiting_store: Dictionary = {} # setAchievement yapıldı, storeStats sonucu bekleniyor
var _progress_seen: Dictionary = {} # bu oturumdaki son ilerleme (ilk değer taban kabul edilir)
var _stats_dirty: bool = false
var _store_requested: bool = false
var _evaluate_requested: bool = false
var _retry_wait: float = 0.0
var _store_wait: float = 0.0
var _error_log: Array[String] = []
var _reported: Dictionary = {}
var _api_override: Object = null # testler sahte Steam verir
var _snapshot_override: Callable = Callable() # testler sahte oyun durumu verir
var _stats_signal_api: Object = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	store.enabled = DisplayServer.get_name() != "headless" # testler diske yazmaz
	load_table()
	_report_if(store.load_from_disk())
	_connect_sources.call_deferred()


func load_table() -> void:
	var table: Dictionary = Rules.load_table(table_path)
	definitions = table["achievements"]
	stat_definitions = table["stats"]
	table_errors.assign(table["errors"])
	for error: String in table_errors:
		_report("tablo hatası: " + error)


## Değerlendirmeyi sonraki kareye toplar (aynı karedeki olaylar tek değerlendirme yapar)
func request_evaluation(_a: Variant = null, _b: Variant = null) -> void:
	_evaluate_requested = true


func _process(delta: float) -> void:
	if _evaluate_requested:
		_evaluate_requested = false
		evaluate()
	_retry_wait -= delta
	_store_wait -= delta
	if _get_api() == null:
		return
	var retry_due: bool = _retry_wait <= 0.0 and not store.pending_achievements(_awaiting_store).is_empty()
	if _store_requested or (_stats_dirty and _store_wait <= 0.0) or retry_due:
		flush()


## Kilitli başarımların koşullarını sınar; sağlananları açar, istatistikleri günceller
func evaluate() -> void:
	var snapshot: Dictionary = _snapshot_override.call() if _snapshot_override.is_valid() else Rules.snapshot_from(self)
	for definition: Dictionary in definitions:
		var api_name: String = str(definition.get("api_name", ""))
		if store.unlocked.has(api_name):
			continue
		if Rules.is_met(definition, snapshot):
			unlock(api_name)
		else:
			_update_progress(api_name, Rules.progress_of(definition, snapshot))
	var stats_changed: bool = false
	for stat: Dictionary in stat_definitions:
		var api_name: String = str(stat.get("api_name", ""))
		var value: int = Rules.stat_value(str(stat.get("source", "")), snapshot)
		if value > int(store.stats_best.get(api_name, 0)):
			store.stats_best[api_name] = value
			stats_changed = true
	if stats_changed:
		_stats_dirty = true
		_report_if(store.save_to_disk())


## Başarımı açar (yalnızca tablodaki API adları). Zaten açıksa bir şey yapmaz.
func unlock(api_name: String) -> bool:
	if store.unlocked.has(api_name) or _find_definition(api_name).is_empty():
		return false
	store.unlocked[api_name] = int(Time.get_unix_time_from_system())
	print("[Başarım] Açıldı: %s" % api_name)
	_report_if(store.save_to_disk())
	achievement_unlocked.emit(api_name)
	_push_achievement(api_name)
	return true


func is_unlocked(api_name: String) -> bool:
	return store.unlocked.has(api_name)


func is_synced(api_name: String) -> bool:
	return store.synced.has(api_name)


func get_stat_value(api_name: String) -> int:
	return int(store.stats_best.get(api_name, 0))


## Oyun içi ilerleme yüzdesi (tablodaki başarımlara göre; kural achievement_rules.gd'de)
func get_completion_percent() -> int:
	var count: int = 0
	for definition: Dictionary in definitions:
		if store.unlocked.has(str(definition.get("api_name", ""))):
			count += 1
	return Rules.completion_percent(count, definitions.size())


func get_error_log() -> Array[String]:
	return _error_log.duplicate()


# --- Steam gönderimi ---

## Bekleyen başarımları ve istatistikleri Steam'e gönderir (Steam yoksa bir şey yapmaz)
func flush() -> void:
	var api: Object = _get_api()
	if api == null:
		return
	_retry_wait = RETRY_INTERVAL
	for api_name: String in store.pending_achievements(_awaiting_store):
		_push_achievement(api_name)
	if _stats_dirty:
		_stats_dirty = false
		for api_name: Variant in store.stats_best.keys():
			if not bool(api.setStatInt(str(api_name), int(store.stats_best[api_name]))):
				_report("setStatInt başarısız: %s (istatistik Steamworks'te tanımlı mı?)" % api_name)
		_store_requested = true
		_store_wait = STATS_STORE_INTERVAL
	if _store_requested:
		_store_requested = false
		if not bool(api.storeStats()):
			_report("storeStats başarısız; bekleyenler sonraki denemede yeniden gönderilecek")
			_awaiting_store.clear()


func _push_achievement(api_name: String) -> void:
	var api: Object = _get_api()
	if api == null:
		return # Steam yok: başarım yerelde bekler, Steam hazır olunca gönderilir
	if bool(api.setAchievement(api_name)):
		_awaiting_store[api_name] = true
		_store_requested = true
	else:
		_report("setAchievement başarısız: %s (API Name Steamworks'te tanımlı mı?)" % api_name)


## Steam hazır olunca: panelde olmayan adları bildirir, Steam'de zaten açık olanları alır, bekleyenleri gönderir
func on_steam_ready(is_ready: bool = true) -> void:
	var api: Object = _get_api()
	if not is_ready or api == null:
		return
	if api != _stats_signal_api and api.has_signal("user_stats_stored"):
		_stats_signal_api = api
		api.connect("user_stats_stored", _on_user_stats_stored)
	for definition: Dictionary in definitions:
		var api_name: String = str(definition.get("api_name", ""))
		var state: Variant = api.getAchievement(api_name)
		if not state is Dictionary or not bool((state as Dictionary).get("ret", false)):
			_report("Steamworks'te tanımlı değil: %s" % api_name)
		elif bool((state as Dictionary).get("achieved", false)):
			if not store.unlocked.has(api_name):
				store.unlocked[api_name] = int(Time.get_unix_time_from_system())
			store.synced[api_name] = true
	_report_if(store.save_to_disk())
	_stats_dirty = not store.stats_best.is_empty()
	flush()


func _on_user_stats_stored(_game_id: int, result: int) -> void:
	if result == STEAM_RESULT_OK:
		for api_name: Variant in _awaiting_store.keys():
			store.synced[api_name] = true
		_report_if(store.save_to_disk())
	else:
		_report("Steam istatistik kaydı başarısız (sonuç %d); yeniden denenecek" % result)
		_retry_wait = RETRY_INTERVAL
	_awaiting_store.clear()


## İlerleme bildirimi: oturumun ilk değeri tabandır; yalnızca oturum içinde artan ve daha önce
## gösterilmemiş adımlar Steam'e bildirilir (her açılışta aynı bildirim çıkmaz)
func _update_progress(api_name: String, progress: Vector2i) -> void:
	if progress.x <= 0 or progress.x >= progress.y:
		return
	var seen: int = int(_progress_seen.get(api_name, -1))
	_progress_seen[api_name] = progress.x
	if seen < 0 or progress.x <= seen or progress.x <= int(store.progress_sent.get(api_name, 0)):
		return
	var api: Object = _get_api()
	if api != null and bool(api.indicateAchievementProgress(api_name, progress.x, progress.y)):
		store.progress_sent[api_name] = progress.x
		_report_if(store.save_to_disk())


func _get_api() -> Object:
	if _api_override != null:
		return _api_override
	var steam: Node = get_node_or_null("/root/SteamService")
	return steam.get_api() if steam != null and steam.has_method("get_api") else null


func _connect_sources() -> void:
	for path: String in SOURCES.keys():
		var node: Node = get_node_or_null(path)
		for signal_name: String in SOURCES[path]:
			if node != null and node.has_signal(signal_name) and not node.is_connected(signal_name, request_evaluation):
				node.connect(signal_name, request_evaluation)
	var steam: Node = get_node_or_null("/root/SteamService")
	if steam != null and steam.has_signal("initialized") and steam.has_signal("shutting_down"):
		steam.initialized.connect(on_steam_ready)
		steam.shutting_down.connect(flush)
		if steam.is_ready():
			on_steam_ready(true)
	request_evaluation()


func _find_definition(api_name: String) -> Dictionary:
	for definition: Dictionary in definitions:
		if str(definition.get("api_name", "")) == api_name:
			return definition
	return {}


func _report_if(message: String) -> void:
	if not message.is_empty():
		_report(message)


## Hata ayıklanabilir kayıt: her farklı hata oturumda bir kez uyarı olarak yazılır
func _report(message: String) -> void:
	_error_log.append("%s %s" % [Time.get_time_string_from_system(), message])
	if _error_log.size() > MAX_LOG:
		_error_log.remove_at(0)
	if not _reported.has(message):
		_reported[message] = true
		push_warning("[Başarım] " + message)
