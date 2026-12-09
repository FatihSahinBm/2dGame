extends RefCounted

## res://scripts/components/achievement_store.gd
## Story 2D-107: başarımların yerel kaydı (user://achievements.json).
## Başarımlar kayıt yuvasına değil hesaba/kuruluma bağlıdır; bu yüzden SaveManager yuvalarından ayrı
## tutulur. Steam'e henüz ulaşmamış başarımlar burada "bekliyor" olarak kalır ve sonra gönderilir.

const VERSION: int = 1

var path: String = "user://achievements.json"
## false ise (başsız çalışma/testler) diske dokunulmaz
var enabled: bool = true
var unlocked: Dictionary = {} # API adı -> açılma zamanı (unix)
var synced: Dictionary = {} # Steam'in onayladığı API adları
var stats_best: Dictionary = {} # STAT -> gönderilen en yüksek değer (yalnızca artar)
var progress_sent: Dictionary = {} # API adı -> Steam'de gösterilen son ilerleme


## Kaydı okur; hata metni döndürür (boşsa sorun yok)
func load_from_disk() -> String:
	if not enabled or not FileAccess.file_exists(path):
		return ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return "yerel başarım kaydı okunamadı, boş başlanıyor: %s" % path
	var data: Dictionary = parsed
	unlocked = _dictionary(data.get("unlocked"))
	synced.clear()
	for api_name: Variant in (data.get("synced", []) if data.get("synced") is Array else []):
		synced[str(api_name)] = true
	stats_best = _dictionary(data.get("stats_best"))
	progress_sent = _dictionary(data.get("progress_sent"))
	return ""


## Kaydı yazar; hata metni döndürür (boşsa sorun yok)
func save_to_disk() -> String:
	if not enabled:
		return ""
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "yerel başarım kaydı yazılamadı (%s)" % error_string(FileAccess.get_open_error())
	file.store_string(JSON.stringify({
		"version": VERSION,
		"unlocked": unlocked,
		"synced": synced.keys(),
		"stats_best": stats_best,
		"progress_sent": progress_sent,
	}, "\t"))
	file.close()
	return ""


## Steam'e henüz gönderilmemiş açık başarımlar
func pending_achievements(awaiting: Dictionary) -> Array[String]:
	var pending: Array[String] = []
	for api_name: Variant in unlocked.keys():
		if not synced.has(api_name) and not awaiting.has(api_name):
			pending.append(str(api_name))
	return pending


static func _dictionary(value: Variant) -> Dictionary:
	return (value as Dictionary).duplicate() if value is Dictionary else {}
