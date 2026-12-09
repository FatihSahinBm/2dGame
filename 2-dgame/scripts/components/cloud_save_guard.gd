extends RefCounted

## res://scripts/components/cloud_save_guard.gd
## Story 2D-108: Steam Auto-Cloud ile kayıt eşitlemede sessiz veri kaybını önleyen koruma.
##
## Auto-Cloud yalnızca kayıt yuvası dosyalarını (user://savegame_slot_N.json) eşitler. Steam bu
## dosyaları oyun açılmadan önce indirir; yani bir yuva, bu cihazda yazılmadan değişmiş olabilir.
## Bu bileşen her başarılı kayıttan sonra yuvanın bir CİHAZ KOPYASINI tutar (user://device/,
## buluta gitmez) ve açılışta yuvayı bu kopyayla karşılaştırır:
##   - Aynı kayıt                                  -> eşit, bir şey yapılmaz.
##   - Yuva, cihaz kopyasının devamı (soy kaydında) -> başka cihazdaki yeni ilerleme; kabul edilir.
##   - Yuva, cihaz kopyasının ATASI ya da soyu ayrık, ya da yuva silinmiş
##                                                 -> ÇAKIŞMA: hiçbir sürüm silinmez, oyuncu seçer.
## Soy kaydı: her kayıt bir save_id ve kendinden önceki kayıtların kimliklerini (save_history) taşır.
## Oyuncunun seçmediği sürüm silinmez, user://device/ altına "discarded" olarak taşınır.

const DEVICE_DIR: String = "user://device"
const HISTORY_LIMIT: int = 20

const STATE_NO_DEVICE_COPY: String = "no_device_copy" # bu cihazda bu yuvaya hiç kayıt yazılmadı
const STATE_IN_SYNC: String = "in_sync"
const STATE_CLOUD_NEWER: String = "cloud_newer" # kabul edilir
const STATE_CLOUD_OLDER: String = "cloud_older" # çakışma
const STATE_DIVERGED: String = "diverged" # çakışma
const STATE_CLOUD_DELETED: String = "cloud_deleted" # çakışma
const CONFLICT_STATES: Array[String] = [STATE_CLOUD_OLDER, STATE_DIVERGED, STATE_CLOUD_DELETED]

var device_dir: String = DEVICE_DIR
## Bekleyen çakışmalar: {slot, state, cloud: özet, device: özet}
var conflicts: Array[Dictionary] = []


func device_copy_path(slot: int) -> String:
	return device_dir.path_join("savegame_slot_%d.json" % slot)


func discarded_path(slot: int) -> String:
	return device_dir.path_join("savegame_slot_%d_discarded.json" % slot)


## Yeni kaydın soy bilgisi: yeni kimlik + üzerine yazılan kaydın kimliği ve geçmişi
func next_lineage(primary_path: String) -> Dictionary:
	var previous: Dictionary = read_save(primary_path)
	var history: Array[String] = []
	var previous_id: String = str(previous.get("save_id", ""))
	if not previous_id.is_empty():
		history.append(previous_id)
	for id: Variant in _history(previous):
		if history.size() < HISTORY_LIMIT and not history.has(str(id)):
			history.append(str(id))
	return {"save_id": _new_id(), "save_history": history}


## Başarılı bir kayıttan (veya kurtarmadan) sonra cihaz kopyasını yazar; hata metni döndürür
func record_device_copy(slot: int, content: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(device_dir))
	var file: FileAccess = FileAccess.open(device_copy_path(slot), FileAccess.WRITE)
	if file == null:
		return "cihaz kopyası yazılamadı (%s)" % error_string(FileAccess.get_open_error())
	file.store_string(content)
	file.close()
	return ""


func remove_device_copy(slot: int) -> void:
	if FileAccess.file_exists(device_copy_path(slot)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(device_copy_path(slot)))


## Yuvanın durumunu sınar; kabul edilen bulut güncellemesinde cihaz kopyasını yeniler,
## çakışmayı listeye ekler. Durum adını döndürür.
func check_slot(slot: int, primary_path: String) -> String:
	var device_path: String = device_copy_path(slot)
	if not FileAccess.file_exists(device_path):
		return STATE_NO_DEVICE_COPY
	var device_text: String = FileAccess.get_file_as_string(device_path)
	var primary_exists: bool = FileAccess.file_exists(primary_path)
	var primary_text: String = FileAccess.get_file_as_string(primary_path) if primary_exists else ""
	var state: String = classify(_parse(primary_text), _parse(device_text), primary_exists, primary_text == device_text)
	if state == STATE_CLOUD_NEWER:
		record_device_copy(slot, primary_text)
	elif CONFLICT_STATES.has(state):
		_remove_conflict(slot)
		conflicts.append({
			"slot": slot,
			"state": state,
			"cloud": summarize(_parse(primary_text)) if primary_exists else {},
			"device": summarize(_parse(device_text)),
		})
	return state


func check_all(primary_path_for: Callable, slot_count: int) -> Array[Dictionary]:
	conflicts.clear()
	for slot: int in range(1, slot_count + 1):
		check_slot(slot, str(primary_path_for.call(slot)))
	return conflicts


## Soy kaydına göre sınıflandırma (dosya içeriğine dokunmaz)
static func classify(primary: Dictionary, device: Dictionary, primary_exists: bool, identical: bool) -> String:
	if not primary_exists:
		return STATE_CLOUD_DELETED
	if identical:
		return STATE_IN_SYNC
	var primary_id: String = str(primary.get("save_id", ""))
	var device_id: String = str(device.get("save_id", ""))
	if not primary_id.is_empty() and primary_id == device_id:
		return STATE_IN_SYNC
	if not device_id.is_empty() and _history(primary).has(device_id):
		return STATE_CLOUD_NEWER
	if not primary_id.is_empty() and _history(device).has(primary_id):
		return STATE_CLOUD_OLDER
	return STATE_DIVERGED


## Çakışmayı oyuncunun seçimiyle çözer. keep_device: bu cihazdaki sürüm yuvaya yazılır.
## Seçilmeyen sürüm silinmez, discarded dosyasına taşınır. Hata metni döndürür.
func resolve(slot: int, primary_path: String, keep_device: bool) -> String:
	var device_path: String = device_copy_path(slot)
	if not FileAccess.file_exists(device_path):
		return "yuva %d için cihaz kopyası yok" % slot
	var device_text: String = FileAccess.get_file_as_string(device_path)
	var primary_text: String = FileAccess.get_file_as_string(primary_path) if FileAccess.file_exists(primary_path) else ""
	var kept: String = device_text if keep_device else primary_text
	var dropped: String = primary_text if keep_device else device_text
	if not dropped.is_empty():
		var error: String = _write(discarded_path(slot), dropped)
		if not error.is_empty():
			return error # Seçilmeyen sürüm korunamadıysa hiçbir şeyi değiştirme
	if kept.is_empty():
		remove_device_copy(slot) # oyuncu bulutta silinmiş hâli seçti
	else:
		if keep_device:
			var error: String = _write(primary_path, kept)
			if not error.is_empty():
				return error
		record_device_copy(slot, kept)
	_remove_conflict(slot)
	return ""


## Arayüz için özet: zaman, oynama süresi, bölüm
static func summarize(data: Dictionary) -> Dictionary:
	var stage: String = ""
	if data.get("stage_data") is Dictionary:
		stage = str(data["stage_data"].get("current_stage_path", ""))
	var play_time: float = 0.0
	var quest_states: Variant = data.get("quest_states", {})
	if quest_states is Dictionary and quest_states.get("persistent_events") is Dictionary:
		var stats: Variant = quest_states["persistent_events"].get("play_stats", {})
		play_time = float(stats.get("play_time", 0.0)) if stats is Dictionary else 0.0
	return {
		"timestamp": str(data.get("timestamp", "")),
		"saved_at_unix": int(data.get("saved_at_unix", 0)),
		"play_time": play_time,
		"stage_path": stage,
		"valid": not data.is_empty(),
	}


static func read_save(path: String) -> Dictionary:
	return _parse(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}


static func _parse(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	return parsed as Dictionary if parsed is Dictionary else {}


static func _history(data: Dictionary) -> Array:
	return data.get("save_history", []) if data.get("save_history") is Array else []


func _remove_conflict(slot: int) -> void:
	for i: int in range(conflicts.size() - 1, -1, -1):
		if int(conflicts[i]["slot"]) == slot:
			conflicts.remove_at(i)


func _write(path: String, content: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "%s yazılamadı (%s)" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(content)
	file.close()
	return ""


static func _new_id() -> String:
	var crypto: Crypto = Crypto.new()
	return crypto.generate_random_bytes(8).hex_encode()
