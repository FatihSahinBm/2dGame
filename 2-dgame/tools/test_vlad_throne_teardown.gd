extends SceneTree

## res://tools/test_vlad_throne_teardown.gd
## Taht odası kapatılırken "Vlad yenildi" akışının çalışmaması gerekir.
## Hata: bölüm betiği Vlad düğümünün sahneden her çıkışını yenilgi sayıyordu; bölüm kapatılınca
## (sahne değişimi, yeniden başlatma, oyundan çıkış) istatistik ve görev yanlış işleniyor, zafer
## müziği ile son sözler kapanış sırasında başlatılıyor ve süreç aralıklı olarak çöküyordu.
## Çalıştırma: godot --headless --path . --script res://tools/test_vlad_throne_teardown.gd

const LEVEL: String = "res://scenes/levels/vlad/stage_3_throne_room.tscn"

var _failed: bool = false
var _completed_stages: Array[String] = []


func _initialize() -> void:
	await process_frame
	print("\n=== TEST: Taht Odası Kapanışı ===")
	var stats: Node = root.get_node_or_null("PlayStats")
	var quests: Node = root.get_node_or_null("QuestManager")
	_check(stats != null and quests != null, "PlayStats ve QuestManager yüklü.")
	if stats == null or quests == null:
		quit(1)
		return
	quests.objective_completed.connect(func(_quest: String, stage: String, _desc: String) -> void: _completed_stages.append(stage))

	# 1. Boss hayattayken bölüm kapatılır: yenilgi işlenmemeli
	stats.bosses_defeated.erase("vlad")
	var level: Node = await _open_level()
	var was_defeated: bool = bool(level.get("_boss_defeated"))
	level.queue_free()
	await _frames(4)
	_check(not was_defeated and not stats.bosses_defeated.has("vlad"), "Bölüm kapatılınca Vlad yenilmiş sayılmıyor (istatistik değişmedi).")
	_check(not _completed_stages.has("defeat_vlad"), "Bölüm kapatılınca 'Vlad'ı yen' görev aşaması tamamlanmıyor.")

	# 2. Boss gerçekten ölüp sahneden çıkarsa yenilgi yine işlenir (çıkış sinyali yolu)
	level = await _open_level()
	level.set_physics_process(false) # Yalnızca düğümün sahneden çıkışı tetiklesin
	var boss: Node = level.get("vlad_boss")
	boss.current_health = 0
	boss.queue_free()
	await _frames(4)
	_check(bool(level.get("_boss_defeated")) and stats.bosses_defeated.has("vlad"), "Canı sıfırlanan Vlad sahneden çıkınca yenilgi işleniyor.")
	stats.bosses_defeated.erase("vlad")
	level.queue_free()
	await _frames(4)

	if _failed:
		printerr("SONUÇ: TAHT ODASI KAPANIŞ TESTİ BAŞARISIZ")
		quit(1)
	else:
		print("SONUÇ: TAHT ODASI KAPANIŞ TESTİ BAŞARILI")
		quit(0)


func _open_level() -> Node:
	var level: Node = (load(LEVEL) as PackedScene).instantiate()
	root.add_child(level)
	await _frames(6)
	return level


func _frames(count: int) -> void:
	for i: int in range(count):
		await physics_frame


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		_failed = true
		printerr("FAIL: " + message)
