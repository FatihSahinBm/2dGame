extends RefCounted

## res://scripts/components/achievement_rules.gd
## Story 2D-107: başarım tablosunu okur, doğrular ve koşulları değerlendirir.
## Durumdan bağımsızdır: koşullar, AchievementService'in oyun durumundan topladığı bir
## anlık görüntü (snapshot) sözlüğüne karşı değerlendirilir. Bu sayede kurallar sahnesiz sınanabilir.
##
## Anlık görüntü anahtarları:
##   bosses_defeated: Array[String]   chapters_completed: Array[String]   ending: String
##   corruption: int   allies_sacrificed: int   heart_pieces: int
##   codex_unlocked: int   codex_percent: int   flags: Dictionary (ör. {"commander_rescued": true})

const API_NAME_PATTERN: String = "^[A-Z][A-Z0-9_]*$"
const CONDITION_TYPES: Array[String] = ["boss_defeated", "chapter_completed", "ending", "flag", "at_least", "at_most"]
const NUMERIC_STATS: Array[String] = ["corruption", "allies_sacrificed", "heart_pieces", "codex_unlocked", "codex_percent", "bosses_defeated", "chapters_completed"]


## Tabloyu okur: {"achievements": [...], "stats": [...], "errors": [...]}
static func load_table(path: String) -> Dictionary:
	var result: Dictionary = {"achievements": [], "stats": [], "errors": []}
	if not FileAccess.file_exists(path):
		(result["errors"] as Array).append("tablo bulunamadı: %s" % path)
		return result
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		(result["errors"] as Array).append("tablo JSON olarak okunamadı: %s" % path)
		return result
	result["achievements"] = (parsed as Dictionary).get("achievements", [])
	result["stats"] = (parsed as Dictionary).get("stats", [])
	result["errors"] = validate(result["achievements"], result["stats"])
	return result


## Tablo hatalarını döndürür (boşsa tablo geçerli)
static func validate(achievements: Array, stats: Array) -> Array[String]:
	var errors: Array[String] = []
	var regex: RegEx = RegEx.create_from_string(API_NAME_PATTERN)
	var seen: Dictionary = {}
	for entry: Variant in achievements + stats:
		var api_name: String = str((entry as Dictionary).get("api_name", "")) if entry is Dictionary else ""
		if regex.search(api_name) == null:
			errors.append("geçersiz API adı: '%s'" % api_name)
		elif seen.has(api_name):
			errors.append("API adı iki kez tanımlı: %s" % api_name)
		seen[api_name] = true
	for entry: Variant in achievements:
		var conditions: Array = (entry as Dictionary).get("conditions", []) if entry is Dictionary else []
		if conditions.is_empty():
			errors.append("koşulsuz başarım: %s" % str((entry as Dictionary).get("api_name", "")))
		for condition: Variant in conditions:
			var kind: String = str((condition as Dictionary).get("type", "")) if condition is Dictionary else ""
			if not CONDITION_TYPES.has(kind):
				errors.append("bilinmeyen koşul türü '%s' (%s)" % [kind, str(entry.get("api_name", ""))])
			elif kind in ["at_least", "at_most"] and not NUMERIC_STATS.has(str(condition.get("stat", ""))):
				errors.append("bilinmeyen sayaç '%s' (%s)" % [str(condition.get("stat", "")), str(entry.get("api_name", ""))])
	for entry: Variant in stats:
		if entry is Dictionary and not NUMERIC_STATS.has(str(entry.get("source", ""))):
			errors.append("bilinmeyen istatistik kaynağı '%s' (%s)" % [str(entry.get("source", "")), str(entry.get("api_name", ""))])
	return errors


## Başarımın TÜM koşulları sağlanıyor mu (koşullar VE ile bağlanır)
static func is_met(definition: Dictionary, snapshot: Dictionary) -> bool:
	var conditions: Array = definition.get("conditions", [])
	if conditions.is_empty():
		return false
	for condition: Variant in conditions:
		if not condition is Dictionary or not _condition_met(condition as Dictionary, snapshot):
			return false
	return true


static func _condition_met(condition: Dictionary, snapshot: Dictionary) -> bool:
	var id: String = str(condition.get("id", ""))
	match str(condition.get("type", "")):
		"boss_defeated":
			return (snapshot.get("bosses_defeated", []) as Array).has(id)
		"chapter_completed":
			return (snapshot.get("chapters_completed", []) as Array).has(id)
		"ending":
			return not id.is_empty() and str(snapshot.get("ending", "")) == id
		"flag":
			return bool((snapshot.get("flags", {}) as Dictionary).get(id, false))
		"at_least":
			return stat_value(str(condition.get("stat", "")), snapshot) >= int(condition.get("value", 0))
		"at_most":
			return stat_value(str(condition.get("stat", "")), snapshot) <= int(condition.get("value", 0))
	return false


## Sayısal değer; dizi tutan anahtarlarda eleman sayısı
static func stat_value(source: String, snapshot: Dictionary) -> int:
	var value: Variant = snapshot.get(source, 0)
	if value is Array:
		return (value as Array).size()
	return int(value) if (value is int or value is float) else 0


## İlerleme gösterilen başarımlarda adım adım ilerleme: Vector2i(şu an, en çok).
## Değer adıma (step) yuvarlanır; ilerlemesi olmayan başarımda Vector2i(-1, -1).
static func progress_of(definition: Dictionary, snapshot: Dictionary) -> Vector2i:
	var progress: Variant = definition.get("progress", null)
	if not progress is Dictionary:
		return Vector2i(-1, -1)
	var maximum: int = maxi(int(progress.get("max", 0)), 1)
	var step: int = maxi(int(progress.get("step", 1)), 1)
	var current: int = clampi(stat_value(str(progress.get("stat", "")), snapshot), 0, maximum)
	return Vector2i((current / step) * step, maximum)


## Oyun durumundan anlık görüntü toplar (autoload'lar yol ile, yoksa ilgili anahtar boş kalır)
static func snapshot_from(node: Node) -> Dictionary:
	var snapshot: Dictionary = {"flags": {}}
	var game_state: Node = node.get_node_or_null("/root/GameState")
	if game_state != null:
		snapshot["chapters_completed"] = game_state.completed_chapters.duplicate()
		snapshot["ending"] = str(game_state.get_recorded_ending())
		snapshot["corruption"] = int(game_state.corruption_score)
		snapshot["allies_sacrificed"] = int(game_state.allies_sacrificed_count)
		snapshot["heart_pieces"] = int(game_state.current_heart_pieces)
		snapshot["flags"] = {"commander_rescued": bool(game_state.is_commander_rescued)}
	var stats: Node = node.get_node_or_null("/root/PlayStats")
	if stats != null and "bosses_defeated" in stats:
		snapshot["bosses_defeated"] = stats.bosses_defeated.duplicate()
	var codex: Node = node.get_node_or_null("/root/CodexManager")
	if codex != null and codex.has_method("get_progress"):
		var progress: Dictionary = codex.get_progress()
		snapshot["codex_unlocked"] = int(progress.get("unlocked", 0))
		snapshot["codex_percent"] = int(progress.get("percentage", 0))
	return snapshot


## Oyun içi tamamlanma yüzdesi: açılan / toplam, aşağı yuvarlanır; gizliler de sayılır.
## %100 yalnızca hepsi açıldığında görülür.
static func completion_percent(unlocked_count: int, total: int) -> int:
	if total <= 0:
		return 0
	return clampi(unlocked_count * 100 / total, 0, 100)
