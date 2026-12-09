extends Node

## res://scripts/autoloads/game_state.gd
## Küresel Oyun Durumu, Ahlak Sistemi ve Yetenek Yönetimi Autoload'u.

signal corruption_changed(new_score: int)
signal ally_betrayed(soldier_type: String, is_drained: bool)
signal ability_unlocked(ability_id: String)
signal sword_rebellion_triggered()
## Bölüm tamamlama, son kaydı, kalp parçası ve hikâye bayrağı değişince (başarımlar dinler)
signal progress_changed(reason: String)

# --- Oyun Sonu Kuralı (tek merkez) ---
## Yozlaşma 0–100 ölçeğindedir. Aşağıdaki eşiklerden HERHANGİ biri sağlanırsa son "god_king",
## aksi halde "redemption" olur. Eşitlik (tam eşik değeri) Tanrı-Kral sayılır.
## Eksik/yüklenmemiş veri 0 kabul edilir, yani varsayılan son Kefaret'tir.
const ENDING_REDEMPTION: String = "redemption"
const ENDING_GOD_KING: String = "god_king"
const ENDING_CORRUPTION_THRESHOLD: int = 50
const ENDING_SACRIFICE_THRESHOLD: int = 3
const ENDING_EVENT_KEY: String = "ending_alignment"

# --- Yozlaşma Kademeleri (HUD, kılıç isyanı ve son kuralı aynı eşikleri kullanır) ---
## 0            -> "pure"      Saf Ruh
## 1 .. 49      -> "tainted"   Lekeli Ruh
## 50 .. 74     -> "corrupted" Yozlaşmış Ruh (kılıç isyanı başlar; Tanrı-Kral sonu kilitlenir)
## 75 .. 100    -> "dark"      Karanlık Ruh (isyan sıklaşır)
const CORRUPTION_MAX: int = 100
const CORRUPTION_HIGH_THRESHOLD: int = ENDING_CORRUPTION_THRESHOLD
const CORRUPTION_EXTREME_THRESHOLD: int = 75

# --- Ahlak ve Yozlaşma Durumu ---
var corruption_score: int = 0:
	set(val):
		corruption_score = clampi(val, 0, CORRUPTION_MAX)
		corruption_changed.emit(corruption_score)

var allies_sacrificed_count: int = 0
var allies_killed_count: int = 0
var current_heart_pieces: int = 1: # 1. Parça (T-Rex) tamamlandı varsayılır
	set(val):
		current_heart_pieces = val
		progress_changed.emit("heart_pieces")

# --- Kazanılan Yetenekler ---
var unlocked_abilities: Array[String] = []

var current_stage_path: String = "res://scenes/levels/vlad/stage_1_forest_camp.tscn"
var is_in_cinematic: bool = false

# --- Bölüm 2 (Vlad) Görev & Hikaye Durumu ---
var is_commander_alive: bool = true
var is_commander_rescued: bool = false:
	set(val):
		is_commander_rescued = val
		progress_changed.emit("commander_rescued")
var has_commander_orders: bool = false
var fatih_audience_completed: bool = false

# --- Bölüm İlerlemesi ---
var completed_chapters: Array[String] = []


# --- Kalıcı Dünya Olayları (Boss yenilgileri, açılan kapılar, kamp ateşleri) ---
var persistent_events: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Bölüm tamamlanma kontrolü
func is_chapter_completed(chapter_id: String) -> bool:
	return completed_chapters.has(chapter_id)


## Bölüm tamamlandı olarak işaretle
func complete_chapter(chapter_id: String) -> void:
	if not completed_chapters.has(chapter_id):
		completed_chapters.append(chapter_id)
		progress_changed.emit("chapter_completed")


## Yozlaşma puanı ekler
func add_corruption(amount: int) -> void:
	var prev_score: int = corruption_score
	corruption_score += amount
	# Yozlaşma yüksek eşiğe (>= 50) yeni ulaştığında veya aşılırsa sinyal üretir
	if prev_score < ENDING_CORRUPTION_THRESHOLD and corruption_score >= ENDING_CORRUPTION_THRESHOLD:
		sword_rebellion_triggered.emit()


## Müttefik askeri kurban etme (Aktif Sömürü)
## Geriye kazanılan can miktarını döndürür
func register_ally_sacrifice(soldier_type: String = "janissary") -> int:
	allies_sacrificed_count += 1
	add_corruption(20) # Aktif sömürü ciddi yozlaşma puanı verir
	ally_betrayed.emit(soldier_type, true)
	# Müttefik kurban edilmesi kılıç ruhunun doğrudan şiddetli isyanına yol açar
	sword_rebellion_triggered.emit()
	return 40 # +40 Can yenileme


## Dost ateşi ile müttefik askeri öldürme (Pasif kaza veya acımasız katletme)
func register_ally_kill(soldier_type: String = "janissary") -> void:
	allies_killed_count += 1
	add_corruption(12)
	ally_betrayed.emit(soldier_type, false)
	sword_rebellion_triggered.emit()


## Yetenek kontrolü
func has_ability(ability_id: String) -> bool:
	return unlocked_abilities.has(ability_id)


## Yeni yetenek kilidi açma
func unlock_ability(ability_id: String) -> void:
	if not unlocked_abilities.has(ability_id):
		unlocked_abilities.append(ability_id)
		ability_unlocked.emit(ability_id)


## Oyun sonu eğilimini döndürür ("redemption" veya "god_king")
func get_ending_alignment() -> String:
	# Eğer müttefik sömürüsü ve katliamı yüksekse Tanrı-Kral yozlaşmasına gider
	if corruption_score >= ENDING_CORRUPTION_THRESHOLD or allies_sacrificed_count >= ENDING_SACRIFICE_THRESHOLD:
		return ENDING_GOD_KING
	return ENDING_REDEMPTION


## Bölüm sonunda verilen kararı kalıcı olaylara işler (kayıt dosyasına yazılır) ve döndürür
func record_ending() -> String:
	var alignment: String = get_ending_alignment()
	persistent_events[ENDING_EVENT_KEY] = alignment
	progress_changed.emit("ending_recorded")
	return alignment


## Kayıtlı son kararını döndürür; henüz bir son görülmediyse boş metin
func get_recorded_ending() -> String:
	return str(persistent_events.get(ENDING_EVENT_KEY, ""))


## Kalıcı olay tamamlanma durumu belirler (Boss yenilgisi, açılan kapı vb.)
func set_event_completed(event_id: String, completed: bool = true) -> void:
	persistent_events[event_id] = completed


## Kalıcı olay tamamlanma durumu sorgular
func is_event_completed(event_id: String) -> bool:
	return persistent_events.get(event_id, false)


## Geçerli yozlaşma kademesi: "pure", "tainted", "corrupted" veya "dark"
func get_corruption_tier() -> String:
	if corruption_score >= CORRUPTION_EXTREME_THRESHOLD:
		return "dark"
	if corruption_score >= CORRUPTION_HIGH_THRESHOLD:
		return "corrupted"
	if corruption_score > 0:
		return "tainted"
	return "pure"


## Yeni oyun / sıfırlama
func reset_state() -> void:
	corruption_score = 0
	allies_sacrificed_count = 0
	allies_killed_count = 0
	unlocked_abilities.clear()
	current_heart_pieces = 0
	completed_chapters.clear()
	persistent_events.clear()
	current_stage_path = "res://scenes/levels/stone_age/stage_1_prehistoric_valley.tscn"
	is_commander_alive = true
	is_commander_rescued = false
	has_commander_orders = false
	fatih_audience_completed = false
