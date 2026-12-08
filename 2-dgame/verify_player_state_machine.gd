extends SceneTree

## res://verify_player_state_machine.gd
## Story 2D-154: Oyuncu Hareketi ve Durum Makinesi.
## Gerçek fizik adımları ve gerçek InputEvent'lerle çalışır.
## Çalıştırma: godot --headless --path . --script res://verify_player_state_machine.gd
## Not: "zorla bitirildi" uyarıları 6. bölümde (takılı durum bekçisi) beklenen çıktıdır.

const Rig = preload("res://tests/player_test_rig.gd")
const FSM = preload("res://scripts/components/player_state_machine.gd")
const S = FSM.State
const A = FSM.Action
const FULL_LOCK: Array = [S.DASH, S.SLIDE, S.ROLL, S.HURT, S.LOCKED, S.DEAD]

var _rig: Rig = Rig.new()
var _p: CharacterBody2D = null


func _initialize() -> void:
	print("\n=== TEST: Oyuncu Durum Makinesi (2D-154) ===")
	await _rig.setup(self)
	_p = _rig.player
	_test_lock_table()
	await _test_basic_movement()
	await _test_direction_change()
	await _test_edges_and_platforms()
	await _test_hurt_death_and_lock()
	await _test_stuck_watchdog()
	await _test_exclusive_states_under_random_input()
	_rig.finish("OYUNCU DURUM MAKİNESİ TESTİ")


## 1. Kilit tablosu her durumu kapsar; tam kilitli durumlar hiçbir eyleme izin vermez
func _test_lock_table() -> void:
	var complete: bool = true
	for value: int in S.values():
		if not FSM.ALLOWED.has(value):
			complete = false
	_rig.check(complete, "Kilit tablosu tüm durumları (%d) tanımlıyor." % S.size())
	var locked: bool = true
	for value: int in FULL_LOCK:
		if not (FSM.ALLOWED[value] as Array).is_empty():
			locked = false
	_rig.check(locked, "Atılma, kayma, takla, hasar, dış kilit ve ölümde tüm eylemler kilitli.")
	_rig.check(not (A.JUMP in FSM.ALLOWED[S.ATTACK]) and not (A.DASH in FSM.ALLOWED[S.DEFEND]), "Saldırıda zıplama, savunmada atılma kilitli.")


## 2. Yürüme/koşma, zıplama, düşme ve yere inme durumları
func _test_basic_movement() -> void:
	await _rig.settle()
	_rig.check(_rig.state() == S.IDLE, "Zeminde girdisizken durum IDLE.")
	_rig.key(KEY_D, true)
	await _rig.frames(40)
	_rig.check(_rig.state() == S.RUN and _p.facing_dir > 0.0, "Sağa girdi: RUN ve yüz sağa.")
	_rig.key(KEY_D, false)
	await _rig.frames(40)
	_rig.check(_rig.state() == S.IDLE and absf(_p.velocity.x) < 1.0, "Girdi bırakılınca karakter durup IDLE'a dönüyor.")
	_rig.seen.clear()
	_rig.key(KEY_SPACE, true)
	await _rig.frames(3)
	_rig.key(KEY_SPACE, false)
	await _rig.frames(180)
	_rig.check(_rig.seen_in_order([S.JUMP, S.FALL, S.LAND, S.IDLE]), "Zıplama döngüsü JUMP → FALL → LAND → IDLE sırasıyla geçiyor.")


## 3. Hızlı yön değişimi
func _test_direction_change() -> void:
	await _rig.settle()
	var facing_ok: bool = true
	var states_ok: bool = true
	for i: int in range(40):
		var go_right: bool = i % 2 == 0
		_rig.key(KEY_D, go_right)
		_rig.key(KEY_A, not go_right)
		await _rig.frames(6)
		if signf(_p.facing_dir) != (1.0 if go_right else -1.0):
			facing_ok = false
		if not (_rig.state() in [S.IDLE, S.RUN, S.LAND]):
			states_ok = false
	_rig.release_all()
	await _rig.frames(40)
	_rig.check(facing_ok, "50 ms aralıkla 40 yön değişiminde yüz yönü her seferinde girdiyi izliyor.")
	_rig.check(states_ok and _rig.state() == S.IDLE, "Hızlı yön değişimi yalnızca IDLE/RUN üretiyor ve sonunda IDLE.")


## 4. Zemin kenarı, dar platform, kenardan düşme ve tek yönlü platform geçişleri
func _test_edges_and_platforms() -> void:
	_rig.add_box(Vector2(3000.0, 500.0), Vector2(30.0, 20.0)) # Dar platform, üstü y=490
	await _rig.settle(3000.0, 490.0)
	var stayed: bool = true
	for i: int in range(60):
		_rig.key(KEY_D, i % 2 == 0)
		_rig.key(KEY_A, i % 2 == 1)
		await _rig.frames(2)
		if not _p.is_on_floor() or not (_rig.state() in [S.IDLE, S.RUN]):
			stayed = false
	_rig.check(stayed, "Dar platformda (30 px) hızlı yön değişimi: zeminde kalıyor, IDLE/RUN.")

	await _rig.settle(3022.0, 490.0) # Gövdenin çoğu kenarın dışında
	await _rig.frames(60)
	_rig.check(_p.is_on_floor() and _rig.seen.is_empty() and _rig.state() == S.IDLE, "Zemin kenarında dururken durum titremiyor (IDLE).")

	_rig.key(KEY_D, true)
	await _rig.frames(150)
	_rig.key(KEY_D, false)
	await _rig.frames(60)
	_rig.check(_rig.seen_in_order([S.FALL, S.LAND]) and _rig.state() == S.IDLE and _p.global_position.y > 590.0, "Kenardan yürüyüp düşme: FALL → LAND, alt zeminde IDLE.")

	_rig.add_box(Vector2(5000.0, 500.0), Vector2(120.0, 16.0), true) # Tek yönlü platform, üstü y=492
	await _rig.settle(5000.0, 600.0)
	_rig.key(KEY_SPACE, true)
	await _rig.frames(3)
	_rig.key(KEY_SPACE, false)
	await _rig.frames(150)
	_rig.check(_p.is_on_floor() and absf(_p.global_position.y - 492.0) < 3.0 and _rig.state() == S.IDLE, "Alttan zıplayınca tek yönlü platformun içinden geçip üstüne iniyor.")
	_rig.seen.clear()
	_rig.key(KEY_S, true)
	_rig.key(KEY_SPACE, true)
	await _rig.frames(3)
	_rig.key(KEY_SPACE, false)
	_rig.key(KEY_S, false)
	await _rig.frames(120)
	_rig.check(_rig.seen_in_order([S.FALL, S.LAND]) and _p.global_position.y > 590.0 and not _p._is_dropping_through and _rig.state() == S.IDLE, "Aşağı + zıplama ile platformdan iniyor; alt zeminde IDLE, geçiş durumu temiz.")


## 5. Hasar, ölüm ve dış kilit (sinematik) hareket kilitleri
func _test_hurt_death_and_lock() -> void:
	await _rig.settle()
	_p.has_sword = true
	_p.take_damage(1)
	await _rig.frames(2)
	_rig.check(_rig.state() == S.HURT, "Hasar alınca durum HURT.")
	_rig.attack_light()
	_rig.key(KEY_SPACE, true)
	_rig.key(KEY_SHIFT, true)
	await _rig.frames(6)
	_rig.check(not _p.is_attacking and not _p.is_dashing and _p.velocity.y > -300.0 and not _p.throw_secondary(), "HURT sırasında saldırı, zıplama, atılma ve fırlatma başlamıyor.")
	_rig.release_all()
	await _rig.frames(60)
	_rig.check(not _p.is_hurt and _rig.state() != S.HURT, "Sersemleme kendiliğinden bitiyor.")
	await _rig.settle()
	_p.perform_light_attack()
	_p.take_damage(1)
	await _rig.frames(2)
	_rig.check(not _p.is_attacking and _rig.state() == S.HURT, "Hasar süren saldırıyı kesiyor.")

	await _rig.settle()
	_p.is_holding_shield = true
	_rig.mouse_right(true)
	await _rig.frames(4)
	_rig.check(_rig.state() == S.DEFEND, "Kalkan eldeyken sağ tık: DEFEND.")
	_p.is_sliding = true
	_p.is_dashing = true
	_p.die()
	await _rig.frames(2)
	_rig.check(_rig.state() == S.DEAD and not (_p.is_defending or _p.is_sliding or _p.is_dashing or _p.is_attacking or _p.is_hurt), "Ölüm süren savunma, kayma ve atılmayı temizliyor (DEAD).")
	_rig.key(KEY_D, true)
	_rig.key(KEY_SPACE, true)
	await _rig.frames(20)
	_rig.check(_rig.state() == S.DEAD and absf(_p.velocity.x) < 1.0 and _p.velocity.y >= 0.0, "Ölüyken hareket ve zıplama girdisi etkisiz.")
	_rig.release_all()
	await _rig.frames(3)
	_p.respawn_at_checkpoint()
	await _rig.frames(60)
	_rig.check(_rig.state() == S.IDLE and _p.col_shape.shape.size == _p.NORMAL_COL_SIZE and _p.get_collision_mask_value(2), "Yeniden doğunca IDLE; çarpışma kutusu ve düşman maskesi normal.")

	await _rig.settle()
	_p.is_holding_shield = true
	_rig.mouse_right(true)
	await _rig.frames(4)
	_p.can_move = false
	await _rig.frames(4)
	_rig.check(_rig.state() == S.LOCKED and not _p.is_defending, "Dış kilit (sinematik) süren savunmayı bitiriyor: LOCKED.")
	_rig.attack_light()
	_rig.key(KEY_D, true)
	_rig.key(KEY_SPACE, true)
	await _rig.frames(12)
	_rig.check(not _p.is_attacking and not _p.is_defending and absf(_p.velocity.x) < 1.0 and _p.is_on_floor(), "LOCKED iken saldırı, savunma, yürüme ve zıplama başlamıyor.")
	_rig.check(not _p.state_machine.can(_p, A.JUMP), "LOCKED iken duvar zıplaması da kilitli (JUMP izni yok).")
	_rig.key(KEY_D, false)
	_rig.mouse_right(false)
	await _rig.frames(3)
	_p.can_move = true # Zıplama tuşu hâlâ basılı
	await _rig.frames(20)
	_rig.check(_rig.state() == S.IDLE and _p.is_on_floor(), "Kilit kalkınca IDLE; kilitte basılı tutulan zıplama tuşu zıplatmıyor.")
	_rig.release_all()


## 6. Normal bitişi kaçan süreli durumlar zorla bitirilir (takılı kalmama)
func _test_stuck_watchdog() -> void:
	await _rig.settle()
	_p.perform_roll()
	_p.anim_sprite.stop() # Animasyon sonu sinyali hiç gelmez
	await _rig.frames(int(FSM.MAX_DURATION[S.ROLL] * 120.0) + 30)
	_rig.check(not _p.is_rolling and _p.col_shape.shape.size == _p.NORMAL_COL_SIZE, "Animasyonu bitmeyen takla süre sınırında bitiyor, kutu normale dönüyor.")
	await _rig.settle()
	_p.is_hurt = true # Zamanlayıcısız sersemleme
	await _rig.frames(int(FSM.MAX_DURATION[S.HURT] * 120.0) + 30)
	_rig.check(not _p.is_hurt, "Zamanlayıcısı kaçan sersemleme süre sınırında bitiyor.")
	await _rig.settle()
	_p.is_attacking = true # Güvenlik zamanlayıcısız saldırı
	_p.anim_sprite.stop()
	await _rig.frames(int(FSM.MAX_DURATION[S.ATTACK] * 120.0) + 30)
	_rig.check(not _p.is_attacking, "Bitmeyen saldırı süre sınırında bitiyor.")
	await _rig.settle()
	_p.is_dashing = true # Zamanlayıcısız atılma
	_p.set_collision_mask_value(2, false)
	await _rig.frames(int(FSM.MAX_DURATION[S.DASH] * 120.0) + 30)
	_rig.check(not _p.is_dashing and _p.get_collision_mask_value(2), "Bitmeyen atılma süre sınırında bitiyor, düşman çarpışması geri açılıyor.")


## 7. Rastgele girdi altında çelişen durum oluşmaz; girdi kesilince karakter takılı kalmaz
func _test_exclusive_states_under_random_input() -> void:
	await _rig.settle()
	_p.has_sword = true
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 154
	var keys: Array[Key] = [KEY_A, KEY_D, KEY_S, KEY_SPACE, KEY_SHIFT, KEY_CTRL, KEY_C, KEY_J, KEY_K]
	var violations: int = 0
	for step: int in range(360):
		_rig.key(keys[rng.randi() % keys.size()], rng.randf() < 0.6)
		if rng.randf() < 0.08:
			_rig.mouse_right(rng.randf() < 0.5)
		if rng.randf() < 0.05:
			_p.is_holding_shield = not _p.is_holding_shield
		if rng.randf() < 0.04:
			_p.take_damage(1)
		for i: int in range(4):
			await physics_frame
			if not _flags_consistent():
				violations += 1
	_rig.check(violations == 0, "12 sn rastgele girdide çelişen durum bayrağı oluşmadı (ihlal: %d)." % violations)
	_rig.release_all()
	await _rig.frames(360)
	_rig.check(_rig.state() == S.IDLE and _p.is_on_floor() and _flags_consistent(), "Tüm girdiler kesilince karakter IDLE'a dönüyor (son durum: %s)." % _rig.state_text())


## Aynı anda en çok bir kesintisiz durum etkin olabilir; saldırı ve savunma bunlarla çakışamaz
func _flags_consistent() -> bool:
	var exclusive: int = int(_p.is_hurt) + int(_p.is_dashing) + int(_p.is_sliding) + int(_p.is_rolling)
	if _p.is_dead or exclusive > 1:
		return false
	if _p.is_attacking and (exclusive > 0 or _p.is_defending):
		return false
	return not (_p.is_defending and exclusive > 0)
