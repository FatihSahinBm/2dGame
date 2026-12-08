extends SceneTree

## res://tools/capture_wallachia_minions.gd
## Story 2D-142: Ghoul ve Kalkanlı Muhafız sprite'larının oyun içi görüntüsünü alır.
## Gerçek pencerede çalıştırılır (headless modda görüntü üretilmez):
##   godot --path . --script res://tools/capture_wallachia_minions.gd

const LEVEL: String = "res://scenes/levels/vlad/stage_2_castle_dungeon.tscn"
const OUT_DIR: String = "../output/wallachia_minions"
const SETTLE_SEC: float = 1.5
const CAMERA_ZOOM: Vector2 = Vector2(2.0, 2.0)
const CAMERA_LIFT: Vector2 = Vector2(0.0, -40.0)
## çıktı dosyası -> karakterin sahnedeki düğüm adı
const SHOTS: Dictionary = {
	"ingame_ghoul": "Enemies/CorridorGhoul",
	"ingame_shield_guard": "Enemies/CorridorShieldGuard",
}


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	var level: Node = (load(LEVEL) as PackedScene).instantiate()
	root.add_child(level)
	current_scene = level
	await create_timer(SETTLE_SEC).timeout

	var box: Node = get_first_node_in_group("dialogue_box")
	if box and box.has_method("skip_dialogue"):
		box.skip_dialogue()

	var cam: Camera2D = Camera2D.new()
	cam.zoom = CAMERA_ZOOM
	level.add_child(cam)
	cam.make_current()

	var failed: int = 0
	for shot: String in SHOTS:
		var target: Node2D = level.get_node_or_null(SHOTS[shot]) as Node2D
		if target == null:
			push_error("Sahnede bulunamadı: %s" % SHOTS[shot])
			failed += 1
			continue
		cam.global_position = target.global_position + CAMERA_LIFT
		cam.reset_smoothing()
		for i: int in range(20):
			await process_frame
		root.get_texture().get_image().save_png("%s/%s.png" % [OUT_DIR, shot])
		print("Kaydedildi: %s/%s.png" % [OUT_DIR, shot])
	quit(1 if failed > 0 else 0)
