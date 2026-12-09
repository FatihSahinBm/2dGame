extends Node

## res://scripts/autoloads/steam_service.gd
## Story 2D-106: Steamworks çekirdek entegrasyonu (GodotSteam GDExtension 4.24, Steamworks 1.65).
##
## Yaşam döngüsü: açılışta Steam başlatılır, her karede Steam geri çağrıları işlenir, kapanışta
## Steam kapatılır. Oyunun geri kalanı Steam'e doğrudan değil bu servis üzerinden erişir.
##
## Steam yoksa (ürün kararı): oyun BAĞIMSIZ MODDA çalışmaya devam eder. Eklenti yüklenmemişse,
## Steam istemcisi kapalıysa veya başlatma başarısız olursa hata fırlatılmaz, tek bir uyarı
## satırı yazılır ve Steam'e bağlı özellikler sessizce devre dışı kalır.
## Kimlik kuralı: kullanıcı adı ve Steam kimliği yalnızca başlatma başarılıysa okunur; aksi
## hâlde boş ad ve 0 döner (başlatılmamış API'ye çağrı yapılmaz).
## Overlay kuralı: Steam Overlay bir bölüm oynanırken açılırsa oyun duraklatılır ve overlay
## kapanınca, duraklatmayı bu servis yaptıysa devam ettirilir. Oyuncunun kendi duraklatması
## (duraklatma menüsü) overlay kapanınca bozulmaz.
## Başsız (headless) çalışmada — testler, içe aktarma — Steam başlatılmaz.

signal initialized(is_ready: bool)
signal overlay_toggled(active: bool)
## Steam kapatılmadan hemen önce (bekleyen başarım/istatistik gönderimi için)
signal shutting_down()

enum Status { NOT_STARTED, DISABLED, EXTENSION_MISSING, INIT_FAILED, READY, SHUT_DOWN }

const CONFIG_PATH: String = "res://data/steam/steam_config.json"
const SINGLETON_NAME: String = "Steam"
const INIT_RESULT_OK: int = 0
## Servisin kullandığı API: kurulu eklenti sürümüne karşı verify_steam_service.gd ile doğrulanır
const REQUIRED_METHODS: Array[String] = ["steamInitEx", "steamShutdown", "run_callbacks", "getPersonaName", "getSteamID"]
const REQUIRED_SIGNALS: Array[String] = ["overlay_toggled", "steam_shutdown"]

var config_path: String = CONFIG_PATH
var status: Status = Status.NOT_STARTED
var status_message: String = ""
var app_id: int = 0
var pause_on_overlay: bool = true
var is_overlay_active: bool = false

var _api: Object = null
var _persona_name: String = ""
var _steam_id: int = 0
var _paused_by_overlay: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # Geri çağrılar oyun duraklatılmışken de işlenir
	set_process(false)
	if DisplayServer.get_name() == "headless":
		_finish(Status.DISABLED, "başsız çalışma")
		return
	initialize()


## Steam'i başlatır. `api` verilmezse kurulu GodotSteam tekili kullanılır (testler sahte API verir).
func initialize(api: Object = null) -> bool:
	if status == Status.READY:
		return true
	var config: Dictionary = _load_config()
	app_id = int(config.get("app_id", 0))
	pause_on_overlay = bool(config.get("pause_on_overlay", true))
	if not bool(config.get("enabled", true)):
		return _finish(Status.DISABLED, "yapılandırmada kapalı")
	_api = api if api != null else _find_extension()
	if _api == null:
		return _finish(Status.EXTENSION_MISSING, "GodotSteam eklentisi yüklü değil")
	for method: String in REQUIRED_METHODS:
		if not _api.has_method(method):
			_api = null
			return _finish(Status.EXTENSION_MISSING, "eklentide '%s' yok (sürüm uyumsuz)" % method)

	var result: Variant = _api.steamInitEx(app_id, false)
	var code: int = int((result as Dictionary).get("status", -1)) if result is Dictionary else -1
	if code != INIT_RESULT_OK:
		var reason: String = str((result as Dictionary).get("verbal", "")) if result is Dictionary else str(result)
		_api = null
		return _finish(Status.INIT_FAILED, "başlatılamadı (kod %d): %s" % [code, reason])

	# Kimlik yalnızca başarılı başlatmadan sonra okunur
	_persona_name = str(_api.getPersonaName())
	_steam_id = int(_api.getSteamID())
	for signal_name: String in REQUIRED_SIGNALS:
		if _api.has_signal(signal_name):
			_api.connect(signal_name, _on_overlay_toggled if signal_name == "overlay_toggled" else _on_steam_shutdown)
	set_process(true)
	return _finish(Status.READY, "uygulama %d" % app_id)


func is_ready() -> bool:
	return status == Status.READY


## Steam kullanıcı adı; Steam hazır değilse boş döner
func get_persona_name() -> String:
	return _persona_name if is_ready() else ""


## Steam hazırsa GodotSteam API nesnesi, değilse null (başarım servisi kullanır)
func get_api() -> Object:
	return _api if is_ready() else null


## 64 bit Steam kimliği; Steam hazır değilse 0 döner
func get_steam_id() -> int:
	return _steam_id if is_ready() else 0


func get_status_name() -> String:
	return str(Status.find_key(status))


func _process(_delta: float) -> void:
	if _api != null:
		_api.run_callbacks()


func _exit_tree() -> void:
	shutdown()


## Steam'i kapatır (oyundan çıkışta kendiliğinden çağrılır; yeniden çağırmak zararsızdır)
func shutdown() -> void:
	if status != Status.READY or _api == null:
		return
	_release_overlay_pause()
	shutting_down.emit()
	_api.steamShutdown()
	_detach_api()
	status = Status.SHUT_DOWN
	status_message = "kapatıldı"


func _finish(new_status: Status, message: String) -> bool:
	status = new_status
	status_message = message
	if new_status == Status.READY:
		print("[Steam] Hazır: %s" % message)
	elif new_status == Status.DISABLED:
		print("[Steam] Devre dışı: %s" % message)
	else:
		push_warning("[Steam] Bağımsız mod: %s" % message)
	initialized.emit(new_status == Status.READY)
	return new_status == Status.READY


func _on_overlay_toggled(active: bool, _user_initiated: bool = false, _toggled_app_id: int = 0) -> void:
	is_overlay_active = active
	if active:
		if pause_on_overlay and _is_in_level() and not get_tree().paused:
			get_tree().paused = true
			_paused_by_overlay = true
	else:
		_release_overlay_pause()
	overlay_toggled.emit(active)


func _release_overlay_pause() -> void:
	if _paused_by_overlay and is_inside_tree():
		get_tree().paused = false
	_paused_by_overlay = false


## Steam istemcisi oyun açıkken kapatıldı: oyun bağımsız modda sürer
func _on_steam_shutdown() -> void:
	if status != Status.READY:
		return
	_release_overlay_pause()
	_detach_api()
	status = Status.SHUT_DOWN
	status_message = "Steam istemcisi kapandı"
	push_warning("[Steam] Bağımsız mod: %s" % status_message)


## API ile bağı keser: geri çağrılar durur, sinyaller çözülür
func _detach_api() -> void:
	set_process(false)
	is_overlay_active = false
	if _api != null:
		for signal_name: String in REQUIRED_SIGNALS:
			var handler: Callable = _on_overlay_toggled if signal_name == "overlay_toggled" else _on_steam_shutdown
			if _api.has_signal(signal_name) and _api.is_connected(signal_name, handler):
				_api.disconnect(signal_name, handler)
	_api = null


func _is_in_level() -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path.contains("/levels/")


func _find_extension() -> Object:
	return Engine.get_singleton(SINGLETON_NAME) if Engine.has_singleton(SINGLETON_NAME) else null


func _load_config() -> Dictionary:
	if not FileAccess.file_exists(config_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(config_path))
	return parsed as Dictionary if parsed is Dictionary else {}
