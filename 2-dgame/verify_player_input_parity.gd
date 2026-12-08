extends SceneTree

## res://verify_player_input_parity.gd
## Story 2D-154: Klavye/fare ve kontrolcü aynı temel hareket kurallarını kullanır.
## Her eylem iki cihazla da gerçek InputEvent olarak verilir; sonuç durumlar karşılaştırılır.
## Çalıştırma: godot --headless --path . --script res://verify_player_input_parity.gd

const Rig = preload("res://tests/player_test_rig.gd")
const FSM = preload("res://scripts/components/player_state_machine.gd")
const S = FSM.State

var _rig: Rig = Rig.new()
var _p: CharacterBody2D = null


func _initialize() -> void:
	print("\n=== TEST: Klavye / Kontrolcü Hareket Kuralı Eşliği (2D-154) ===")
	await _rig.setup(self)
	_p = _rig.player
	_p.has_sword = true

	# 1. Yürüme/koşma: aynı azami hız ve aynı durum
	var key_speed: float = await _run_speed(func() -> void: _rig.key(KEY_D, true))
	var pad_speed: float = await _run_speed(func() -> void: _rig.axis(JOY_AXIS_LEFT_X, 1.0))
	_rig.check(is_equal_approx(key_speed, _p.speed) and is_equal_approx(pad_speed, _p.speed), "Koşma hızı iki cihazda da aynı (%.0f / %.0f)." % [key_speed, pad_speed])

	# 2. Zıplama
	var key_jump: float = await _peak_rise(func() -> void: _rig.key(KEY_SPACE, true))
	var pad_jump: float = await _peak_rise(func() -> void: _rig.joy(JOY_BUTTON_A, true))
	_rig.check(is_equal_approx(key_jump, _p.jump_velocity) and is_equal_approx(pad_jump, _p.jump_velocity), "Zıplama hızı iki cihazda da aynı (%.0f / %.0f)." % [key_jump, pad_jump])

	# 3. Atılma, eğilme ve takla aynı durumlara götürür
	_rig.check(await _reaches(func() -> void: _rig.key(KEY_SHIFT, true), S.DASH), "Klavye (Shift) atılması DASH durumuna geçiyor.")
	_rig.check(await _reaches(func() -> void: _rig.joy(JOY_BUTTON_B, true), S.DASH), "Kontrolcü (B) atılması DASH durumuna geçiyor.")
	_rig.check(await _reaches(func() -> void: _rig.key(KEY_CTRL, true), S.CROUCH), "Klavye (Ctrl) eğilmesi CROUCH durumuna geçiyor.")
	_rig.check(await _reaches(func() -> void: _rig.joy(JOY_BUTTON_RIGHT_STICK, true), S.CROUCH), "Kontrolcü (R3) eğilmesi CROUCH durumuna geçiyor.")
	_rig.check(await _reaches(func() -> void: _rig.key(KEY_C, true), S.ROLL), "Klavye (C) taklası ROLL durumuna geçiyor.")
	_rig.check(await _reaches(func() -> void: Input.action_press("roll"), S.ROLL), "'roll' eylemine bağlanan girdi (kontrolcü dahil) ROLL durumuna geçiyor.")

	# 4. Savunma: kalkan eldeyken ağır saldırı girdisi iki cihazda da savunmadır
	_rig.check(await _reaches(func() -> void: _rig.mouse_right(true), S.DEFEND, true), "Kalkan eldeyken fare sağ tık: DEFEND.")
	_rig.check(await _reaches(func() -> void: _rig.joy(JOY_BUTTON_Y, true), S.DEFEND, true), "Kalkan eldeyken kontrolcü ağır saldırı (Y): DEFEND.")
	await _rig.settle()
	_p.is_holding_shield = true
	_rig.key(KEY_K, true)
	await _rig.frames(6)
	_rig.check(not _p.is_defending and _p.is_attacking, "Klavye ağır saldırı tuşu (K) kalkan eldeyken de ağır saldırıdır.")

	# 5. Kilitler cihazdan bağımsızdır
	await _rig.settle()
	_p.take_damage(1)
	await _rig.frames(2)
	_rig.joy(JOY_BUTTON_A, true)
	_rig.joy(JOY_BUTTON_B, true)
	_rig.axis(JOY_AXIS_LEFT_X, 1.0)
	await _rig.frames(6)
	_rig.check(_rig.state() == S.HURT and not _p.is_dashing and _p.velocity.y > -300.0, "HURT sırasında kontrolcü zıplama/atılma girdisi de kilitli.")
	await _rig.settle()
	_p.can_move = false
	await _rig.frames(2)
	_rig.joy(JOY_BUTTON_A, true)
	_rig.joy(JOY_BUTTON_B, true)
	_rig.axis(JOY_AXIS_LEFT_X, 1.0)
	await _rig.frames(12)
	_rig.check(_rig.state() == S.LOCKED and _p.is_on_floor() and absf(_p.velocity.x) < 1.0, "Dış kilitte (sinematik) kontrolcü girdisi de etkisiz.")

	# 6. Girdi kesilince (çubuk bırakılır / tuşlar kalkar) karakter takılı kalmaz
	_p.can_move = true
	await _rig.frames(40)
	_rig.axis(JOY_AXIS_LEFT_X, 0.0)
	_rig.release_all()
	await _rig.frames(240)
	_rig.check(_rig.state() == S.IDLE and absf(_p.velocity.x) < 1.0, "Kontrolcü girdisi kesilince karakter IDLE'a dönüyor (son durum: %s)." % _rig.state_text())

	await _rig.settle()
	_rig.finish("HAREKET KURALI EŞLİĞİ TESTİ")


## Verilen girdiyle 60 kare koşar; ulaşılan yatay hızı döndürür
func _run_speed(press: Callable) -> float:
	await _rig.settle()
	press.call()
	await _rig.frames(60)
	return _p.velocity.x if _rig.state() == S.RUN else -1.0


## Verilen girdiyle zıplar; görülen en yüksek yükselme hızını (en negatif y) döndürür
func _peak_rise(press: Callable) -> float:
	await _rig.settle()
	press.call()
	var peak: float = 0.0
	for i: int in range(12):
		await physics_frame
		peak = minf(peak, _p.velocity.y)
	return peak


## Verilen girdiden sonra 12 kare içinde hedef duruma geçildi mi?
func _reaches(press: Callable, target: int, with_shield: bool = false) -> bool:
	await _rig.settle()
	_p.is_holding_shield = with_shield
	press.call()
	for i: int in range(12):
		await physics_frame
		if _rig.state() == target:
			return true
	return false
