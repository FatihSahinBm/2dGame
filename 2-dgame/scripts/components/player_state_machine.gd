extends RefCounted

## res://scripts/components/player_state_machine.gd
## Story 2D-154: Oyuncu Hareketi ve Durum Makinesi.
##
## Oyuncunun `is_*` bayrakları başka betikler tarafından da okunup yazıldığı için (sinematik
## yöneticisi, kılıç isyanı, diyalog kutusu, testler) bayraklar doğruluk kaynağı olarak kalır.
## Bu bileşen onların üzerine üç şey ekler:
##   1. Tek ve açık bir durum (State): bayraklardan öncelik sırasıyla çözülür.
##   2. Hareket kilitleri (ALLOWED): her durumda hangi eylemin başlayabileceği tek tabloda durur.
##   3. Tutarlılık: çelişen bayraklar temizlenir, süreli durumlar takılı kalırsa zorla bitirilir.
## Oyuncu betiği yeni bir eylem başlatmadan önce `can()` sorar; cihaz ayrımı yoktur.

signal state_changed(previous: int, current: int)

enum State {
	IDLE,        # Zeminde, duruyor
	RUN,         # Zeminde, yürüyor/koşuyor
	JUMP,        # Havada, yükseliyor
	FALL,        # Havada, düşüyor (kenardan çıkma ve platformdan aşağı inme dahil)
	LAND,        # Yere inme: havadan zemine temasın ilk anı
	CROUCH,      # Eğilme / eğilerek yürüme
	WALL_SLIDE,  # Duvar kayması
	DASH,        # Atılma (kan sisi atılması dahil)
	SLIDE,       # Zemin kayması
	ROLL,        # Takla
	ATTACK,      # Saldırı (hafif, kombo, ağır, eğilerek, havadan iniş)
	DEFEND,      # Kalkanla savunma
	HURT,        # Hasar alma / sersemleme
	LOCKED,      # Dış kilit: sinematik, diyalog, yakalanma (can_move == false)
	DEAD,        # Ölüm
}

enum Action { MOVE, TURN, JUMP, DASH, ROLL, SLIDE, CROUCH, DROP_THROUGH, ATTACK, DEFEND, THROW }

const LAND_DURATION: float = 0.08
const RUN_SPEED_THRESHOLD: float = 10.0

const _GROUNDED: Array = [
	Action.MOVE, Action.TURN, Action.JUMP, Action.DASH, Action.ROLL, Action.SLIDE,
	Action.CROUCH, Action.DROP_THROUGH, Action.ATTACK, Action.DEFEND, Action.THROW,
]
const _AIRBORNE: Array = [
	Action.MOVE, Action.TURN, Action.JUMP, Action.DASH, Action.ATTACK, Action.DEFEND, Action.THROW,
]

## Hareket kilitleri: durum -> o durumdayken başlatılabilen eylemler.
## Listede olmayan eylem o durumda kilitlidir. Boş liste tam kilit demektir.
const ALLOWED: Dictionary = {
	State.IDLE: _GROUNDED,
	State.RUN: _GROUNDED,
	State.LAND: _GROUNDED,
	State.JUMP: _AIRBORNE,
	State.FALL: _AIRBORNE,
	State.CROUCH: [
		Action.MOVE, Action.TURN, Action.ROLL, Action.SLIDE, Action.CROUCH,
		Action.DROP_THROUGH, Action.ATTACK, Action.DEFEND, Action.THROW,
	],
	State.WALL_SLIDE: [Action.MOVE, Action.JUMP, Action.DASH, Action.ATTACK, Action.DEFEND, Action.THROW],
	State.ATTACK: [Action.MOVE, Action.TURN, Action.DEFEND, Action.THROW],
	State.DEFEND: [Action.MOVE, Action.TURN, Action.DEFEND, Action.THROW],
	State.DASH: [],
	State.SLIDE: [],
	State.ROLL: [],
	State.HURT: [],
	State.LOCKED: [],
	State.DEAD: [],
}

## Süreli durumların üst sınırı (sn). Normal bitiş (zamanlayıcı / animasyon sonu) kaçarsa
## durum bu süreden sonra zorla bitirilir; karakter takılı kalmaz.
const MAX_DURATION: Dictionary = {
	State.DASH: 0.6,
	State.SLIDE: 1.5,
	State.ROLL: 1.2,
	State.HURT: 0.8,
	State.ATTACK: 2.2,
}

var state: int = State.IDLE
var previous_state: int = State.IDLE
var time_in_state: float = 0.0

var _land_timer: float = 0.0
var _was_airborne: bool = false


static func state_name(value: int) -> String:
	var key: Variant = State.find_key(value)
	return str(key) if key != null else "UNKNOWN"


## Bayraklardan geçerli durumu çözer. Sıra önceliktir: üstteki durum alttakini bastırır.
func resolve(player: Node) -> int:
	if player.is_dead:
		return State.DEAD
	if player.is_hurt:
		return State.HURT
	if player.is_dashing:
		return State.DASH
	if player.is_sliding:
		return State.SLIDE
	if player.is_rolling:
		return State.ROLL
	if player.is_attacking:
		return State.ATTACK
	if not player.can_move:
		return State.LOCKED
	if player.is_defending:
		return State.DEFEND
	if player.is_crouching:
		return State.CROUCH
	if player.is_wall_sliding:
		return State.WALL_SLIDE
	if not player.is_on_floor():
		return State.JUMP if player.velocity.y < 0.0 else State.FALL
	if _land_timer > 0.0:
		return State.LAND
	return State.RUN if absf(player.velocity.x) > RUN_SPEED_THRESHOLD else State.IDLE


## Eylem şu an başlatılabilir mi? Durum her çağrıda bayraklardan yeniden çözülür; böylece
## fizik karesi dışında gelen girdiler (_unhandled_input) bayat duruma göre karar vermez.
func can(player: Node, action: int) -> bool:
	if not player.can_move:
		return false
	return action in ALLOWED[resolve(player)]


## Her fizik karesinde bir kez çağrılır.
func update(player: Node, delta: float) -> int:
	_enforce_exclusive(player)

	var on_floor: bool = player.is_on_floor()
	if on_floor and _was_airborne:
		_land_timer = LAND_DURATION
	else:
		_land_timer = maxf(_land_timer - delta, 0.0)
	_was_airborne = not on_floor

	var next: int = resolve(player)
	if next != state:
		_change_state(next)
		return state

	time_in_state += delta
	if MAX_DURATION.has(state) and time_in_state > float(MAX_DURATION[state]):
		push_warning("PlayerStateMachine: %s durumu %.2f sn'yi aştı, zorla bitirildi." % [state_name(state), time_in_state])
		_force_exit(player, state)
		_change_state(resolve(player))
	return state


func _change_state(next: int) -> void:
	if next == state:
		return
	previous_state = state
	state = next
	time_in_state = 0.0
	state_changed.emit(previous_state, state)


## Ölüm ve hasar, süren diğer tüm eylemleri keser: çelişen bayrak kalmaz.
func _enforce_exclusive(player: Node) -> void:
	if not (player.is_dead or player.is_hurt):
		return
	if player.is_dead:
		player.is_hurt = false
	_end_attack(player)
	_end_defend(player)
	_end_dash(player)
	_end_slide(player)
	_end_roll(player)
	if player.is_wall_sliding:
		player.is_wall_sliding = false
		if player.visual_node:
			player.visual_node.scale.x = player.facing_dir


func _force_exit(player: Node, stuck_state: int) -> void:
	match stuck_state:
		State.DASH:
			_end_dash(player)
		State.SLIDE:
			_end_slide(player)
		State.ROLL:
			_end_roll(player)
		State.HURT:
			player.is_hurt = false
		State.ATTACK:
			_end_attack(player)


func _end_attack(player: Node) -> void:
	if not player.is_attacking:
		return
	if player.has_method("cancel_plunge"):
		player.cancel_plunge()
	player.is_attacking = false
	player.is_parry_active = false
	player.current_attack_type = ""
	if player.attack_area:
		player.attack_area.monitoring = false


func _end_defend(player: Node) -> void:
	if not player.is_defending:
		return
	player.is_defending = false
	player.block_timer = 0.0
	if player.parabolic_shield:
		player.parabolic_shield.deactivate()
	if player.visual_node:
		player.visual_node.rotation_degrees = 0.0
	player.defense_state_changed.emit(false)


func _end_dash(player: Node) -> void:
	if not player.is_dashing:
		return
	if player.has_method("_end_blood_mist_dash"):
		player._end_blood_mist_dash()
	player.is_dashing = false
	player.set_collision_mask_value(2, true)


func _end_slide(player: Node) -> void:
	if player.is_sliding:
		player._stop_slide()


## Takla bitişi tavan duyarlıdır: alçak bir engelin altındaysa karakter eğilmiş kalır.
func _end_roll(player: Node) -> void:
	if not player.is_rolling:
		return
	player.is_rolling = false
	if player._has_ceiling_overhead():
		player.is_crouching = true
	else:
		player._set_collision_box(player.NORMAL_COL_SIZE, player.NORMAL_COL_POS)
