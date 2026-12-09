extends SceneTree

## res://verify_steam_service.gd
## Story 2D-106: Steamworks çekirdek entegrasyonu.
## Steam istemcisi veya hesabı gerektirmez: başarı yolu sahte bir API ile, kurulu eklentinin
## imzaları ClassDB üzerinden, gerçek başlatmanın başarısızlık yolu ise Steam kapalıyken sınanır.
## Çalıştırma: godot --headless --path . --script res://verify_steam_service.gd

const SERVICE: GDScript = preload("res://scripts/autoloads/steam_service.gd")
const EXPECTED_VERSION: String = "4.24" # docs/steam_entegrasyonu.md ile aynı olmalı
const TEST_CONFIG: String = "user://verify_steam_config.json"

var _failed: bool = false


## GodotSteam'in servisçe kullanılan yüzeyini taklit eder
class FakeSteam extends RefCounted:
	signal overlay_toggled(active: bool, user_initiated: bool, app_id: int)
	signal steam_shutdown()
	var init_result: Dictionary = {"status": 0, "verbal": "ok"}
	var calls: Array[String] = []
	var callbacks_run: int = 0

	func steamInitEx(app_id: int, _embed_callbacks: bool) -> Dictionary:
		calls.append("steamInitEx:%d" % app_id)
		return init_result

	func steamShutdown() -> void:
		calls.append("steamShutdown")

	func run_callbacks() -> void:
		callbacks_run += 1

	func getPersonaName() -> String:
		calls.append("getPersonaName")
		return "TestOyuncu"

	func getSteamID() -> int:
		calls.append("getSteamID")
		return 76561190000000001


func _initialize() -> void:
	await process_frame
	print("\n=== TEST: Steam Servisi (2D-106) ===")
	_test_installed_extension()
	_test_headless_autoload()
	await _test_success_path()
	_test_failure_paths()
	await _test_overlay()
	await _test_shutdown()
	_test_real_init_without_steam()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG))
	paused = false
	if _failed:
		printerr("SONUÇ: STEAM SERVİSİ TESTİ BAŞARISIZ")
		quit(1)
	else:
		print("SONUÇ: STEAM SERVİSİ TESTİ BAŞARILI")
		quit(0)


func _new_service() -> Node:
	var service: Node = SERVICE.new()
	root.add_child(service) # Başsız çalışmada _ready Steam'i başlatmaz
	return service


## 1. Kurulu eklenti sürümü ve servisin kullandığı API imzaları
func _test_installed_extension() -> void:
	_check(ClassDB.class_exists("Steam") and Engine.has_singleton("Steam"), "GodotSteam eklentisi yüklü (Steam tekili var).")
	if not Engine.has_singleton("Steam"):
		return
	var steam: Object = Engine.get_singleton("Steam")
	_check(str(steam.get_godotsteam_version()) == EXPECTED_VERSION, "Kurulu sürüm belgelenen sürümle aynı (%s)." % steam.get_godotsteam_version())
	var methods: Dictionary = {}
	for method: Dictionary in ClassDB.class_get_method_list("Steam", true):
		methods[method["name"]] = method
	var all_present: bool = true
	for name: String in SERVICE.REQUIRED_METHODS:
		if not methods.has(name):
			all_present = false
	_check(all_present, "Servisin kullandığı tüm yöntemler eklentide var: %s." % ", ".join(SERVICE.REQUIRED_METHODS))
	var init: Dictionary = methods.get("steamInitEx", {})
	var init_args: Array = init.get("args", [])
	_check(init_args.size() == 2 and init_args[0]["type"] == TYPE_INT and init_args[1]["type"] == TYPE_BOOL and init["return"]["type"] == TYPE_DICTIONARY, "steamInitEx(app_id: int, embed_callbacks: bool) -> Dictionary imzası doğru.")
	_check(methods.get("getPersonaName", {}).get("return", {}).get("type") == TYPE_STRING and methods.get("getSteamID", {}).get("return", {}).get("type") == TYPE_INT, "getPersonaName -> String, getSteamID -> int.")
	var signals: Dictionary = {}
	for sig: Dictionary in ClassDB.class_get_signal_list("Steam", true):
		signals[sig["name"]] = sig
	var overlay_args: Array = signals.get("overlay_toggled", {}).get("args", [])
	_check(overlay_args.size() == 3 and overlay_args[0]["type"] == TYPE_BOOL and signals.has("steam_shutdown"), "overlay_toggled(active, user_initiated, app_id) ve steam_shutdown sinyalleri var.")


## 2. Başsız çalışmada otomatik yüklenen servis Steam'i başlatmaz
func _test_headless_autoload() -> void:
	var service: Node = root.get_node_or_null("SteamService")
	_check(service != null, "SteamService otomatik yükleniyor.")
	if service == null:
		return
	_check(service.status == service.Status.DISABLED and not service.is_ready() and service.get_persona_name() == "" and service.get_steam_id() == 0, "Başsız çalışmada Steam başlatılmıyor; kimlik boş.")


## 3. Başarılı başlatma: kimlik okunur, geri çağrılar her karede işlenir
func _test_success_path() -> void:
	var fake: FakeSteam = FakeSteam.new()
	var service: Node = _new_service()
	var events: Array = []
	service.initialized.connect(func(is_ready: bool) -> void: events.append(is_ready))
	_check(service.initialize(fake) and service.is_ready() and events == [true], "Başarılı başlatmada durum READY ve 'initialized(true)' yayılıyor.")
	_check(fake.calls == ["steamInitEx:480", "getPersonaName", "getSteamID"], "Kimlik yalnızca başlatma başarılı olduktan sonra okunuyor (uygulama kimliği 480).")
	_check(service.get_persona_name() == "TestOyuncu" and service.get_steam_id() == 76561190000000001, "Kullanıcı adı ve Steam kimliği servis üzerinden okunuyor.")
	for i: int in range(5):
		await process_frame
	_check(fake.callbacks_run >= 4, "Steam geri çağrıları her karede işleniyor (%d kare)." % fake.callbacks_run)
	service.free()


## 4. Hata durumları: oyun bağımsız modda sürer, kimlik hiç okunmaz
func _test_failure_paths() -> void:
	var fake: FakeSteam = FakeSteam.new()
	fake.init_result = {"status": 2, "verbal": "Steam is probably not running."}
	var service: Node = _new_service()
	var events: Array = []
	service.initialized.connect(func(is_ready: bool) -> void: events.append(is_ready))
	_check(not service.initialize(fake) and service.status == service.Status.INIT_FAILED and events == [false], "Steam çalışmıyorsa durum INIT_FAILED; hata fırlatılmıyor.")
	_check(fake.calls == ["steamInitEx:480"] and service.get_persona_name() == "" and service.get_steam_id() == 0, "Başarısız başlatmada kimlik API'si hiç çağrılmıyor; ad boş, kimlik 0.")
	_check(service.status_message.contains("not running") and not service.is_processing(), "Hata nedeni kayda geçiyor ve geri çağrı döngüsü başlamıyor.")
	service.free()

	var incomplete: RefCounted = RefCounted.new() # Beklenen yöntemleri olmayan nesne
	var mismatched: Node = _new_service()
	_check(not mismatched.initialize(incomplete) and mismatched.status == mismatched.Status.EXTENSION_MISSING, "Uyumsuz/eksik eklentide durum EXTENSION_MISSING.")
	mismatched.free()

	var file: FileAccess = FileAccess.open(TEST_CONFIG, FileAccess.WRITE)
	file.store_string(JSON.stringify({"enabled": false, "app_id": 480}))
	file.close()
	var disabled_fake: FakeSteam = FakeSteam.new()
	var disabled: Node = _new_service()
	disabled.config_path = TEST_CONFIG
	_check(not disabled.initialize(disabled_fake) and disabled.status == disabled.Status.DISABLED and disabled_fake.calls.is_empty(), "Yapılandırmada kapatılınca Steam'e hiç dokunulmuyor.")
	disabled.free()


## 5. Overlay: bölümde oyunu duraklatır, kapanınca yalnızca kendi duraklatmasını kaldırır
func _test_overlay() -> void:
	var fake: FakeSteam = FakeSteam.new()
	var service: Node = _new_service()
	service.initialize(fake)
	var seen: Array = []
	service.overlay_toggled.connect(func(active: bool) -> void: seen.append(active))
	var level: Node = Node.new()
	level.scene_file_path = "res://scenes/levels/vlad/stage_1_camp.tscn"
	root.add_child(level)
	current_scene = level

	fake.overlay_toggled.emit(true, true, 480)
	_check(paused and service.is_overlay_active and seen == [true], "Bölümde overlay açılınca algılanıyor ve oyun duraklıyor.")
	var before: int = fake.callbacks_run
	for i: int in range(4):
		await process_frame
	_check(fake.callbacks_run > before, "Oyun duraklatılmışken de Steam geri çağrıları işleniyor (overlay kapanışı kaçmaz).")
	fake.overlay_toggled.emit(false, true, 480)
	_check(not paused and not service.is_overlay_active and seen == [true, false], "Overlay kapanınca oyun devam ediyor.")

	paused = true # Oyuncu kendi duraklatmış
	fake.overlay_toggled.emit(true, true, 480)
	fake.overlay_toggled.emit(false, true, 480)
	_check(paused, "Oyuncunun kendi duraklatması overlay kapanınca bozulmuyor.")
	paused = false

	level.scene_file_path = "res://scenes/ui/main_menu.tscn"
	fake.overlay_toggled.emit(true, true, 480)
	_check(not paused and service.is_overlay_active, "Bölüm dışında (menü) overlay oyunu duraklatmıyor ama algılanıyor.")
	fake.overlay_toggled.emit(false, true, 480)

	service.pause_on_overlay = false
	level.scene_file_path = "res://scenes/levels/vlad/stage_1_camp.tscn"
	fake.overlay_toggled.emit(true, true, 480)
	_check(not paused, "'pause_on_overlay' kapalıyken overlay oyunu duraklatmıyor.")
	fake.overlay_toggled.emit(false, true, 480)
	current_scene = null
	level.free()
	service.free()


## 6. Kapanış: Steam bir kez kapatılır; istemci oyun açıkken kapanırsa oyun sürer
func _test_shutdown() -> void:
	var fake: FakeSteam = FakeSteam.new()
	var service: Node = _new_service()
	service.initialize(fake)
	service.shutdown()
	service.shutdown()
	_check(fake.calls.count("steamShutdown") == 1 and service.status == service.Status.SHUT_DOWN and service.get_persona_name() == "", "Kapatma Steam'i bir kez kapatıyor; sonrasında kimlik boş.")
	var runs: int = fake.callbacks_run
	fake.overlay_toggled.emit(true, true, 480)
	for i: int in range(3):
		await process_frame
	_check(fake.callbacks_run == runs and not paused, "Kapatıldıktan sonra geri çağrı ve overlay olayı işlenmiyor.")
	service.free()

	var exit_fake: FakeSteam = FakeSteam.new()
	var exiting: Node = _new_service()
	exiting.initialize(exit_fake)
	exiting.free()
	_check(exit_fake.calls.count("steamShutdown") == 1, "Servis sahneden çıkarken (oyundan çıkış) Steam kapatılıyor.")

	var lost_fake: FakeSteam = FakeSteam.new()
	var lost: Node = _new_service()
	lost.initialize(lost_fake)
	lost_fake.steam_shutdown.emit()
	_check(lost.status == lost.Status.SHUT_DOWN and not lost.is_ready() and lost.get_steam_id() == 0 and not lost.is_processing(), "Steam istemcisi oyun açıkken kapanırsa oyun bağımsız modda sürüyor.")
	lost.free()


## 7. Gerçek eklentiyle başlatma, Steam kapalıyken: kontrollü başarısızlık
func _test_real_init_without_steam() -> void:
	if not Engine.has_singleton("Steam"):
		return
	if bool(Engine.get_singleton("Steam").isSteamRunning()):
		print("ATLANDI: Steam istemcisi açık; gerçek başarısızlık yolu bu koşuda sınanmadı.")
		return
	var service: Node = _new_service()
	var started: int = Time.get_ticks_msec()
	var ok: bool = service.initialize()
	var elapsed: int = Time.get_ticks_msec() - started
	_check(not ok and service.status == service.Status.INIT_FAILED and service.get_persona_name() == "" and elapsed < 3000, "Gerçek eklenti, Steam kapalı: %d ms'de kontrollü başarısızlık (%s)." % [elapsed, service.status_message])
	service.free()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_failed = true
		printerr("FAIL: " + message)
