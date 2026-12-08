extends CharacterBody2D

## res://scripts/enemies/ghoul.gd
## Story 2D-142: Eflak Ghoul'u — hızlı vur-kaç düşmanı.
##
## Davranış: devriye -> oyuncuyu görünce koşarak yaklaşır -> kısa bir işaretten sonra atılır
## (pençe) -> geri çekilir -> yeniden yaklaşır.
## Uygun yüzey kuralı: yalnızca zemindeyken, önünde duvar yokken ve iniş noktasının altı
## zeminse atılır; boşluğa veya duvara doğru atılmaz.
## Güvenli davranış: oyuncuya ulaşamıyorsa (uçurum, duvar, yükseklik farkı) `give_up_time`
## sonra vazgeçip devriyeye döner ve bir süre o hedefi kovalamaz; geri çekilirken uçurumdan inmez.
## Ölümde tek bir çürük sis bulutu (MiasmaCloud) bırakır.

signal health_changed(current_hp: int, max_hp: int)
signal enemy_died(enemy_instance: Node2D)
signal attack_hit(target: Node2D)

enum State { PATROL, APPROACH, TELEGRAPH, ATTACK, RETREAT, HURT, DEAD }

const PoiseComponent = preload("res://scripts/combat/poise_component.gd")
const GroundProbe = preload("res://scripts/components/ground_probe.gd")
const MiasmaCloud = preload("res://scripts/hazards/miasma_cloud.gd")
const CODEX_ID: String = "wallachian_ghoul"

@export_group("Monster Profile")
@export var monster_name: String = "Eflak Ghoul'u"
@export var max_health: int = 70
@export var max_poise: float = 40.0
@export var current_health: int = 70
@export var leaves_miasma: bool = true

@export_group("Movement")
@export var speed: float = 70.0
@export var chase_speed: float = 215.0
@export var retreat_speed: float = 170.0
@export var gravity: float = 1200.0
@export var direction: int = -1
## Devriye, doğduğu noktadan en çok bu kadar uzaklaşır (0 = sınırsız)
@export var patrol_radius: float = 90.0

@export_group("Combat & AI")
@export var attack_damage: int = 14
@export var attack_range: float = 96.0
@export var lunge_speed: float = 330.0
@export var detection_range: float = 320.0
@export var max_reach_height: float = 70.0
@export var telegraph_duration: float = 0.28
@export var retreat_duration: float = 0.75
@export var attack_cooldown: float = 1.1
@export var give_up_time: float = 2.5
@export var lose_interest_time: float = 3.0
@export var knockback_resistance: float = 0.2

var current_state: State = State.PATROL
var is_dead: bool = false
var _attack_timer: float = 0.0
var _state_timer: float = 0.0
var _blocked_time: float = 0.0
var _ignore_target_time: float = 0.0
var _encounter_recorded: bool = false
var _target_node: Node2D = null
var _home_x: float = 0.0

@onready var visual_node: Node2D = $Visual
@onready var anim_sprite: AnimatedSprite2D = $Visual/AnimatedSprite2D
@onready var hitbox_area: Area2D = $Visual/Hitbox
@onready var detection_area: Area2D = $DetectionArea
@onready var health_bar: ProgressBar = $UI/HealthBar


func _ready() -> void:
	PoiseComponent.attach_if_applicable(self)
	add_to_group("enemies")
	add_to_group("damageable")
	add_to_group("undead")
	current_health = max_health
	_home_x = global_position.x
	hitbox_area.monitoring = false
	hitbox_area.body_entered.connect(_on_hitbox_body_entered)
	detection_area.body_entered.connect(_on_detection_body_entered)
	_update_facing()
	_update_health_bar()


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += gravity * delta
	if is_dead:
		velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
		move_and_slide()
		return
	_attack_timer = maxf(_attack_timer - delta, 0.0)
	_ignore_target_time = maxf(_ignore_target_time - delta, 0.0)
	match current_state:
		State.PATROL: _process_patrol()
		State.APPROACH: _process_approach(delta)
		State.TELEGRAPH: _process_telegraph(delta)
		State.ATTACK: _process_attack(delta)
		State.RETREAT: _process_retreat(delta)
		State.HURT: _process_hurt(delta)
	move_and_slide()


func _process_patrol() -> void:
	if _is_target_valid() and _ignore_target_time <= 0.0 and _distance_to_target() <= detection_range:
		_set_state(State.APPROACH)
		return
	var leash_reached: bool = patrol_radius > 0.0 and (global_position.x - _home_x) * float(direction) > patrol_radius
	if is_on_floor() and (leash_reached or GroundProbe.has_wall(self, float(direction) * 16.0) or not GroundProbe.has_floor(self, float(direction) * 18.0)):
		direction = -direction
		_update_facing()
	velocity.x = float(direction) * speed
	_play(&"run", 0.45)


func _process_approach(delta: float) -> void:
	if not _is_target_valid() or _distance_to_target() > detection_range * 1.4:
		_give_up(0.0)
		return
	var to_target: Vector2 = _target_node.global_position - global_position
	direction = 1 if to_target.x >= 0.0 else -1
	_update_facing()
	var reachable: bool = absf(to_target.y) <= max_reach_height
	var blocked: bool = is_on_floor() and (GroundProbe.has_wall(self, float(direction) * 16.0) or not GroundProbe.has_floor(self, float(direction) * 18.0))
	if blocked or not reachable:
		# Ulaşılamıyor: kenarda bekle, süre dolunca vazgeç
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		_play(&"idle")
		_blocked_time += delta
		if _blocked_time >= give_up_time:
			_give_up(lose_interest_time)
		return
	_blocked_time = 0.0
	if absf(to_target.x) <= attack_range and _attack_timer <= 0.0 and can_lunge():
		_set_state(State.TELEGRAPH)
		_state_timer = telegraph_duration
		velocity.x = 0.0
		_play(&"attack", 0.0)
		create_tween().tween_property(visual_node, "modulate", Color(1.7, 0.5, 0.5), telegraph_duration * 0.5)
		return
	if absf(to_target.x) > attack_range * 0.55:
		velocity.x = move_toward(velocity.x, float(direction) * chase_speed, 900.0 * delta)
		_play(&"run")
	else:
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		_play(&"idle")


## Atılma için uygun yüzey: zeminde, önü açık ve iniş noktasının altı zemin
func can_lunge() -> bool:
	if not is_on_floor():
		return false
	var landing_x: float = float(direction) * lunge_speed * 0.3
	return GroundProbe.has_floor(self, landing_x) and not GroundProbe.has_wall(self, landing_x)


func _process_telegraph(delta: float) -> void:
	_state_timer -= delta
	if _state_timer > 0.0:
		return
	visual_node.modulate = Color.WHITE
	_set_state(State.ATTACK)
	_state_timer = 0.34
	velocity = Vector2(float(direction) * lunge_speed, -150.0)
	_play(&"attack")
	hitbox_area.set_deferred("monitoring", true)


func _process_attack(delta: float) -> void:
	_state_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 420.0 * delta)
	if _state_timer <= 0.0 and is_on_floor():
		hitbox_area.set_deferred("monitoring", false)
		_attack_timer = attack_cooldown
		_set_state(State.RETREAT)
		_state_timer = retreat_duration


func _process_retreat(delta: float) -> void:
	_state_timer -= delta
	var away: float = -float(direction)
	# Geri çekilirken uçurumdan inmez, duvara yaslanmaz
	if is_on_floor() and (not GroundProbe.has_floor(self, away * 18.0) or GroundProbe.has_wall(self, away * 16.0)):
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	else:
		velocity.x = move_toward(velocity.x, away * retreat_speed, 700.0 * delta)
	_play(&"run", 0.8)
	if _state_timer <= 0.0:
		_set_state(State.APPROACH if _is_target_valid() else State.PATROL)


func _process_hurt(delta: float) -> void:
	_state_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
	if _state_timer <= 0.0:
		_set_state(State.APPROACH if _is_target_valid() else State.PATROL)


## Hedefi bırakır ve devriyeye döner; `ignore_for` süresince aynı hedefi kovalamaz
func _give_up(ignore_for: float) -> void:
	_ignore_target_time = ignore_for
	_blocked_time = 0.0
	if ignore_for > 0.0:
		direction = -direction # Engelden uzaklaşarak devriye
		_update_facing()
	_set_state(State.PATROL)


func take_damage(amount: int, _source: Variant = null) -> void:
	if is_dead:
		return
	current_health = clampi(current_health - maxi(1, amount), 0, max_health)
	_update_health_bar()
	_ignore_target_time = 0.0 # Vurulan ghoul yeniden saldırganlaşır
	var flash: Tween = create_tween()
	flash.tween_property(visual_node, "modulate", Color(2.4, 0.5, 0.5), 0.05)
	flash.tween_property(visual_node, "modulate", Color.WHITE, 0.12)
	if current_health <= 0:
		_die()
		return
	hitbox_area.set_deferred("monitoring", false)
	_set_state(State.HURT)
	_state_timer = maxf(_state_timer, 0.24)
	velocity.x = -float(direction) * 190.0 * (1.0 - knockback_resistance)
	_play(&"hurt")


## Saldırısı savuşturulunca veya duruşu kırılınca sersemler (Story 2D-127 / 2D-128)
func on_parried(duration: float = 0.9) -> void:
	if is_dead:
		return
	hitbox_area.set_deferred("monitoring", false)
	_set_state(State.HURT)
	_state_timer = maxf(_state_timer, duration)
	velocity.x = 0.0
	_play(&"hurt")


func _die() -> void:
	is_dead = true
	_set_state(State.DEAD)
	hitbox_area.set_deferred("monitoring", false)
	collision_layer = 0
	_play(&"death")
	enemy_died.emit(self)
	var codex: Node = get_node_or_null("/root/CodexManager")
	if codex and codex.has_method("record_kill"):
		codex.record_kill(CODEX_ID)
	if leaves_miasma: # Ölüm başına tek olay: _die yalnızca bir kez çalışır
		MiasmaCloud.spawn(get_parent(), global_position + Vector2(0.0, -14.0))
	var tween: Tween = create_tween()
	tween.tween_interval(1.4)
	tween.tween_property(self, "modulate:a", 0.0, 0.5)
	tween.tween_callback(queue_free)


func _set_state(next: State) -> void:
	current_state = next


func _play(animation: StringName, speed_scale: float = 1.0) -> void:
	anim_sprite.speed_scale = speed_scale
	if anim_sprite.animation != animation or not anim_sprite.is_playing():
		anim_sprite.play(animation)


func _is_target_valid() -> bool:
	return _target_node != null and is_instance_valid(_target_node) and not bool(_target_node.get("is_dead"))


func _distance_to_target() -> float:
	return global_position.distance_to(_target_node.global_position)


func _update_facing() -> void:
	visual_node.scale.x = absf(visual_node.scale.x) * float(direction)


func _update_health_bar() -> void:
	health_bar.max_value = max_health
	health_bar.value = current_health
	health_bar.visible = current_health < max_health and not is_dead
	health_changed.emit(current_health, max_health)


func _on_hitbox_body_entered(body: Node2D) -> void:
	if body.is_in_group("player") and body.has_method("take_damage"):
		body.take_damage(attack_damage, self)
		attack_hit.emit(body)


func _on_detection_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	_target_node = body
	if not _encounter_recorded:
		_encounter_recorded = true
		var codex: Node = get_node_or_null("/root/CodexManager")
		if codex and codex.has_method("record_encounter"):
			codex.record_encounter(CODEX_ID)
