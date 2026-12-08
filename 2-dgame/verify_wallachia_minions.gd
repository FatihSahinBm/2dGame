extends SceneTree

## res://verify_wallachia_minions.gd
## Story 2D-142: Eflak Düşmanları — Ghoul ve Kalkanlı Muhafız.
## Gerçek fizik adımları, üretim oyuncusu ve gerçek düşman sahneleriyle çalışır.
## Çalıştırma: godot --headless --path . --script res://verify_wallachia_minions.gd

const Rig = preload("res://tests/player_test_rig.gd")
const GHOUL: PackedScene = preload("res://scenes/enemies/ghoul.tscn")
const GUARD: PackedScene = preload("res://scenes/enemies/shield_guard.tscn")
const KNIFE: PackedScene = preload("res://scenes/projectiles/throwable_knife.tscn")
const FLOOR_Y: float = 600.0

var _rig: Rig = Rig.new()
var _p: CharacterBody2D = null


func _initialize() -> void:
	print("\n=== TEST: Eflak Düşmanları (2D-142) ===")
	await _rig.setup(self)
	_p = _rig.player
	_p.has_sword = true
	await _test_shield_direction()
	await _test_shield_in_combat()
	await _test_guard_turn_and_attack()
	await _test_ghoul_surface_rule()
	await _test_ghoul_hit_and_run()
	await _test_ghoul_unreachable_target()
	await _test_ghoul_never_stuck()
	await _test_death_miasma()
	_test_codex()
	_rig.finish("EFLAK DÜŞMANLARI TESTİ")


func _spawn(scene: PackedScene, x: float, y: float = FLOOR_Y, facing: int = 1) -> CharacterBody2D:
	var enemy: CharacterBody2D = scene.instantiate()
	enemy.direction = facing
	enemy.position = Vector2(x, y - 2.0)
	root.add_child(enemy)
	return enemy


## Yapay zekâsı durdurulmuş düşmanı zemine oturtur (is_on_floor güncellensin)
func _land(enemy: CharacterBody2D) -> void:
	for i: int in range(40):
		enemy.velocity = Vector2(0.0, 240.0)
		enemy.move_and_slide()
		if enemy.is_on_floor():
			return


func _lost(enemy: CharacterBody2D, before: int) -> int:
	return before - int(enemy.current_health)


## 1. Kalkan yalnızca tanımlı yönden (baktığı yön) gelen saldırıyı azaltır
func _test_shield_direction() -> void:
	await _rig.settle(-3000.0)
	var guard: CharacterBody2D = _spawn(GUARD, 300.0)
	guard.set_physics_process(false) # Yön kuralı tek başına ölçülsün
	var blocked: Array = []
	guard.attack_blocked.connect(func(reduced: int, original: int) -> void: blocked.append([reduced, original]))
	var hp: int = guard.current_health
	guard.take_damage(50, Vector2(400.0, FLOOR_Y))
	_rig.check(_lost(guard, hp) == 10 and blocked == [[10, 50]], "Önden gelen 50 hasar kalkanla 10'a iniyor (%%80 azaltma).")
	hp = guard.current_health
	guard.take_damage(50, Vector2(200.0, FLOOR_Y))
	_rig.check(_lost(guard, hp) == 50 and blocked.size() == 1, "Arkadan gelen saldırı tam hasar veriyor (50).")
	hp = guard.current_health
	guard.take_damage(30)
	_rig.check(_lost(guard, hp) == 30, "Kaynağı bilinmeyen hasar (alan etkisi) kalkandan etkilenmiyor.")
	guard.direction = -1
	hp = guard.current_health
	guard.take_damage(50, Vector2(400.0, FLOOR_Y))
	_rig.check(_lost(guard, hp) == 50, "Muhafız dönünce aynı noktadan gelen saldırı artık arkadan sayılıyor.")
	guard.direction = 1
	guard.current_health = guard.max_health
	guard.on_parried(1.0)
	hp = guard.current_health
	guard.take_damage(40, Vector2(400.0, FLOOR_Y))
	_rig.check(not guard.is_shield_up() and _lost(guard, hp) == 40, "Sersemken kalkan iner: önden de tam hasar alır.")
	guard.free()


## 2. Gerçek oyuncu saldırısı, fırlatılan bıçak ve duruş kırma
func _test_shield_in_combat() -> void:
	var guard: CharacterBody2D = _spawn(GUARD, 300.0, FLOOR_Y, -1) # Sola bakıyor
	guard.set_physics_process(false)
	await _rig.settle(262.0) # Oyuncu solda: muhafızın önünde
	_p.facing_dir = 1.0
	var hp: int = guard.current_health
	_p.perform_heavy_attack()
	await _rig.frames(40)
	_rig.check(_lost(guard, hp) == 11, "Oyuncunun önden ağır saldırısı (55) kalkanla 11 hasar veriyor.")
	await _rig.settle(338.0) # Oyuncu sağda: muhafızın arkasında
	_p.facing_dir = -1.0
	hp = guard.current_health
	_p.perform_heavy_attack()
	await _rig.frames(40)
	_rig.check(_lost(guard, hp) == 55, "Aynı saldırı arkadan tam 55 hasar veriyor.")

	hp = guard.current_health
	var knife: Node2D = KNIFE.instantiate()
	root.add_child(knife)
	knife.launch(Vector2(200.0, FLOOR_Y - 30.0), 1.0, Vector2(520.0, 0.0), _p)
	await _rig.frames(60)
	var knife_loss: int = _lost(guard, hp)
	_rig.check(knife_loss > 0 and knife_loss <= 6, "Önden fırlatılan bıçak (25) kalkanla azaltılıyor (%d hasar)." % knife_loss)

	guard.current_health = guard.max_health
	await _rig.settle(262.0)
	_p.facing_dir = 1.0
	var poise: Node = guard.get_node_or_null("PoiseComponent")
	var hits: int = 0
	while poise != null and not poise.is_broken and hits < 12:
		_p.perform_heavy_attack()
		await _rig.frames(90)
		hits += 1
	_rig.check(poise != null and poise.is_broken and not guard.is_shield_up(), "Duruşu %d ağır vuruşta kırılıyor ve kalkan iniyor." % hits)
	hp = guard.current_health
	guard.take_damage(40, _p)
	_rig.check(_lost(guard, hp) == 40, "Duruşu kırıkken önden gelen saldırı tam hasar veriyor.")
	guard.free()


## 3. Gecikmeli dönüş (arkadan saldırı açıklığı) ve mızrak saldırısı
func _test_guard_turn_and_attack() -> void:
	await _rig.settle(0.0)
	var guard: CharacterBody2D = _spawn(GUARD, 80.0, FLOOR_Y, 1) # Sağa bakıyor, oyuncu arkasında (solda)
	var frames_to_turn: int = 0
	for i: int in range(240):
		await physics_frame
		frames_to_turn += 1
		if guard.direction == -1:
			break
	var seconds: float = frames_to_turn / 120.0
	_rig.check(guard.direction == -1 and seconds >= guard.turn_delay * 0.8 and seconds <= guard.turn_delay + 0.6, "Arkasına geçilince %.2f sn gecikmeyle dönüyor (ayar: %.2f sn)." % [seconds, guard.turn_delay])
	var hits: Array = []
	guard.attack_hit.connect(func(target: Node2D) -> void: hits.append(target))
	var hp: int = _p.current_health
	await _rig.frames(480)
	_rig.check(not hits.is_empty() and int(_p.current_health) < hp, "Önündeki oyuncuya mızrakla saldırıp hasar veriyor.")
	guard.free()


## 4. Ghoul yalnızca uygun yüzeyden atılır
func _test_ghoul_surface_rule() -> void:
	await _rig.settle(-3000.0)
	var ghoul: CharacterBody2D = _spawn(GHOUL, 600.0)
	ghoul.set_physics_process(false)
	_land(ghoul)
	_rig.check(ghoul.can_lunge(), "Düz zeminde, önü açıkken atılabiliyor.")
	ghoul.free()

	_rig.add_box(Vector2(2000.0, 500.0), Vector2(200.0, 20.0)) # Platform, üstü y=490; sağ kenar x=2100
	var edge_ghoul: CharacterBody2D = _spawn(GHOUL, 2080.0, 490.0, 1)
	edge_ghoul.set_physics_process(false)
	_land(edge_ghoul)
	_rig.check(edge_ghoul.is_on_floor() and not edge_ghoul.can_lunge(), "Platform kenarında boşluğa doğru atılmıyor.")
	edge_ghoul.direction = -1
	_rig.check(edge_ghoul.can_lunge(), "Aynı yerde platformun içine doğru atılabiliyor.")
	edge_ghoul.free()

	_rig.add_box(Vector2(1260.0, 540.0), Vector2(40.0, 120.0)) # Duvar, sol yüzü x=1240
	var wall_ghoul: CharacterBody2D = _spawn(GHOUL, 1190.0, FLOOR_Y, 1)
	wall_ghoul.set_physics_process(false)
	_land(wall_ghoul)
	_rig.check(not wall_ghoul.can_lunge(), "Önünde duvar varken atılmıyor.")
	wall_ghoul.free()


## 5. Saldırıya geçiş ve geri çekilme
func _test_ghoul_hit_and_run() -> void:
	await _rig.settle(0.0)
	var ghoul: CharacterBody2D = _spawn(GHOUL, 230.0, FLOOR_Y, -1)
	var hits: Array = []
	var seen_states: Dictionary = {}
	ghoul.attack_hit.connect(func(target: Node2D) -> void: hits.append(target))
	var hp: int = _p.current_health
	var retreat_gain: float = 0.0
	var distance_at_retreat: float = -1.0
	for i: int in range(600):
		await physics_frame
		seen_states[ghoul.current_state] = true
		var distance: float = absf(ghoul.global_position.x - _p.global_position.x)
		if ghoul.current_state == ghoul.State.RETREAT:
			if distance_at_retreat < 0.0:
				distance_at_retreat = distance
			retreat_gain = maxf(retreat_gain, distance - distance_at_retreat)
	_rig.check(seen_states.has(ghoul.State.APPROACH) and seen_states.has(ghoul.State.TELEGRAPH) and seen_states.has(ghoul.State.ATTACK), "Oyuncuyu görünce yaklaşıyor, işaret verip atılıyor.")
	_rig.check(not hits.is_empty() and int(_p.current_health) < hp, "Atılma oyuncuya hasar veriyor (%d isabet)." % hits.size())
	_rig.check(seen_states.has(ghoul.State.RETREAT) and retreat_gain > 25.0, "Saldırıdan sonra geri çekiliyor (%.0f px uzaklaştı)." % retreat_gain)
	ghoul.free()


## 6. Hedefe ulaşamayınca güvenli davranış: düşmez, bekler, vazgeçer
func _test_ghoul_unreachable_target() -> void:
	# Boşlukla ayrılmış iki platform: ghoul solda, oyuncu sağda
	_rig.add_box(Vector2(4000.0, 500.0), Vector2(300.0, 20.0))
	_rig.add_box(Vector2(4420.0, 500.0), Vector2(300.0, 20.0))
	await _rig.settle(4380.0, 490.0)
	var ghoul: CharacterBody2D = _spawn(GHOUL, 4060.0, 490.0, 1)
	var fell: bool = false
	var gave_up: bool = false
	for i: int in range(int((ghoul.give_up_time + 2.0) * 120.0)):
		await physics_frame
		if ghoul.global_position.y > 500.0:
			fell = true
		if ghoul.current_state == ghoul.State.PATROL and ghoul._ignore_target_time > 0.0:
			gave_up = true
	_rig.check(not fell and ghoul.global_position.x < 4150.0, "Boşluğun karşısındaki oyuncuya giderken platformdan düşmüyor.")
	_rig.check(gave_up, "Ulaşamadığı hedeften %.1f sn sonra vazgeçip devriyeye dönüyor." % ghoul.give_up_time)
	ghoul.free()

	# Yüksekteki oyuncu: ghoul aşağıda
	_rig.add_box(Vector2(5200.0, 440.0), Vector2(200.0, 20.0)) # Üstü y=430, zeminden 170 px yukarıda
	await _rig.settle(5200.0, 430.0)
	var low_ghoul: CharacterBody2D = _spawn(GHOUL, 5080.0, FLOOR_Y, 1)
	var attacked: bool = false
	var low_gave_up: bool = false
	for i: int in range(int((low_ghoul.give_up_time + 1.5) * 120.0)):
		await physics_frame
		if low_ghoul.current_state in [low_ghoul.State.TELEGRAPH, low_ghoul.State.ATTACK]:
			attacked = true
		if low_ghoul.current_state == low_ghoul.State.PATROL and low_ghoul._ignore_target_time > 0.0:
			low_gave_up = true
	_rig.check(not attacked and low_gave_up and low_ghoul.is_on_floor(), "Yüksekteki oyuncuya boşa atılmıyor; bekleyip vazgeçiyor.")
	low_ghoul.free()


## 7. Engellerin içinde kalmaz: dar koridorda devriye sürer
func _test_ghoul_never_stuck() -> void:
	await _rig.settle(-3000.0)
	_rig.add_box(Vector2(6000.0, 540.0), Vector2(40.0, 120.0)) # Sol duvar, iç yüz x=6020
	_rig.add_box(Vector2(6260.0, 540.0), Vector2(40.0, 120.0)) # Sağ duvar, iç yüz x=6240
	var ghoul: CharacterBody2D = _spawn(GHOUL, 6130.0, FLOOR_Y, 1)
	ghoul.patrol_radius = 0.0 # Sınırsız devriye: dönüşü duvarlar belirlesin
	var min_x: float = INF
	var max_x: float = -INF
	var turns: int = 0
	var last_direction: int = ghoul.direction
	var inside_wall: bool = false
	for i: int in range(1200):
		await physics_frame
		min_x = minf(min_x, ghoul.global_position.x)
		max_x = maxf(max_x, ghoul.global_position.x)
		if ghoul.direction != last_direction:
			turns += 1
			last_direction = ghoul.direction
		if ghoul.global_position.x < 6020.0 + 12.0 or ghoul.global_position.x > 6240.0 - 12.0:
			inside_wall = true
	_rig.check(not inside_wall and turns >= 3 and max_x - min_x > 120.0, "İki duvar arasında takılmadan devriye atıyor (%d dönüş, %.0f px gezindi)." % [turns, max_x - min_x])
	ghoul.free()

	# Devriye sınırı: açık zeminde doğduğu noktadan uzaklaşmaz (tuzaklara ve uçurumlara sürüklenmez)
	var leashed: CharacterBody2D = _spawn(GHOUL, 6800.0, FLOOR_Y, 1)
	var farthest: float = 0.0
	for i: int in range(960):
		await physics_frame
		farthest = maxf(farthest, absf(leashed.global_position.x - 6800.0))
	_rig.check(farthest > leashed.patrol_radius * 0.6 and farthest <= leashed.patrol_radius + 20.0, "Açık zeminde devriye sınırı içinde kalıyor (en çok %.0f px, sınır %.0f px)." % [farthest, leashed.patrol_radius])
	leashed.free()


## 8. Ölüm sonrası alan etkisi: tek olay, sınırlı hasar, süre bitince kaldırılır
func _test_death_miasma() -> void:
	await _rig.settle(7000.0)
	var ghoul: CharacterBody2D = _spawn(GHOUL, 7020.0, FLOOR_Y, -1)
	ghoul.set_physics_process(false)
	await _rig.frames(3)
	var hp: int = _p.current_health
	ghoul.take_damage(999)
	ghoul.take_damage(999) # İkinci öldürücü darbe yeni bulut üretmemeli
	await _rig.frames(2)
	var clouds: Array = get_nodes_in_group("miasma_cloud")
	_rig.check(clouds.size() == 1, "Ölüm tek bir sis bulutu oluşturuyor (%d adet)." % clouds.size())
	var cloud: Node = clouds[0] if not clouds.is_empty() else null
	var cap: int = int(cloud.max_total_damage) if cloud else 0
	var duration: float = float(cloud.duration) if cloud else 0.0
	await _rig.frames(int((duration + 0.8) * 120.0))
	var loss: int = hp - int(_p.current_health)
	_rig.check(loss > 0 and loss <= cap, "Bulutun içinde kalan oyuncu sınırlı hasar alıyor (%d, üst sınır %d)." % [loss, cap])
	_rig.check(get_nodes_in_group("miasma_cloud").is_empty() and not is_instance_valid(cloud), "Süre bitince (%.1f sn) bulut sahneden kaldırılıyor." % duration)
	hp = _p.current_health
	await _rig.frames(120)
	_rig.check(int(_p.current_health) == hp, "Bulut kalktıktan sonra hasar sürmüyor.")

	await _rig.settle(7400.0)
	var far_ghoul: CharacterBody2D = _spawn(GHOUL, 7600.0, FLOOR_Y, -1)
	far_ghoul.set_physics_process(false)
	hp = _p.current_health
	far_ghoul.take_damage(999)
	await _rig.frames(330)
	_rig.check(int(_p.current_health) == hp, "Menzil dışındaki oyuncu sisten hasar almıyor.")


## 9. Düşman türleri kodeksle ilişkili
func _test_codex() -> void:
	var codex: Node = root.get_node_or_null("CodexManager")
	if codex == null:
		_rig.check(false, "CodexManager yüklü.")
		return
	var ok: bool = true
	for id: String in ["wallachian_ghoul", "wallachian_shield_guard"]:
		var entry: Dictionary = codex.get_entry(id)
		if entry.is_empty() or str(entry.get("title", "")).is_empty() or str(entry.get("title_en", "")).is_empty() or not ResourceLoader.exists(str(entry.get("icon_path", ""))):
			ok = false
	_rig.check(ok, "İki düşmanın kodeks kaydı, İngilizce başlığı ve portresi var.")
	var ghoul_entry: Dictionary = codex.get_entry("wallachian_ghoul")
	_rig.check(bool(ghoul_entry.get("encountered", false)) and int(ghoul_entry.get("kills", 0)) >= 1, "Karşılaşma ve öldürme kodekse işleniyor (ghoul: %d öldürme)." % int(ghoul_entry.get("kills", 0)))
