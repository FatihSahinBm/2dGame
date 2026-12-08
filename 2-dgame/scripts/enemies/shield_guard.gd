extends CharacterBody2D

## res://scripts/enemies/shield_guard.gd
## Story 2D-142: Eflak Kalkanlı Muhafızı — önden gelen saldırıya karşı koyan ağır piyade.
## Kalkan kuralı: kalkan yalnızca muhafızın BAKTIĞI yönden gelen ve kaynağı bilinen saldırıyı
## `front_damage_reduction` oranında azaltır. Arkadan gelen veya kaynağı bilinmeyen (alan etkisi,
## tuzak) hasar tam uygulanır. Sersemken (duruşu kırık / savuşturulmuş) kalkan iner: her yönden
## tam hasar alır.
## Dönüş kuralı: hedef arkasına geçtiğinde muhafız `turn_delay` kadar gecikmeyle döner; oyuncunun
## taktik değiştirip arkadan vurması için açıklık budur.
## Saldırı: hedef önünde ve menzildeyse kısa bir hazırlıktan sonra mızrak saplar.

signal health_changed(current_hp: int, max_hp: int)
signal enemy_died(enemy_instance: Node2D)
signal attack_hit(target: Node2D)
signal attack_blocked(reduced_damage: int, original_damage: int)

enum State { PATROL, APPROACH, ATTACK, STAGGER, DEAD }

const PoiseComponent = preload("res://scripts/combat/poise_component.gd")
const GroundProbe = preload("res://scripts/components/ground_probe.gd")
const CODEX_ID: String = "wallachian_shield_guard"

@export_group("Monster Profile")
@export var monster_name: String = "Eflak Kalkanlı Muhafızı"
@export var max_health: int = 150
@export var max_poise: float = 110.0
@export var current_health: int = 150

@export_group("Shield")
@export_range(0.0, 1.0) var front_damage_reduction: float = 0.8
@export var rear_damage_multiplier: float = 1.0
@export var turn_delay: float = 0.55

@export_group("Movement")
@export var speed: float = 38.0
@export var chase_speed: float = 62.0
@export var gravity: float = 1200.0
@export var direction: int = -1
## Nöbet yeri: devriye, doğduğu noktadan en çok bu kadar uzaklaşır (0 = sınırsız)
@export var patrol_radius: float = 60.0

@export_group("Combat & AI")
@export var attack_damage: int = 20
@export var attack_range: float = 64.0
@export var detection_range: float = 280.0
@export var attack_windup: float = 0.36
@export var attack_active: float = 0.14
@export var attack_recovery: float = 0.42
@export var attack_cooldown: float = 1.6
@export var knockback_resistance: float = 0.85

var current_state: State = State.PATROL
var is_dead: bool = false
var _attack_timer: float = 0.0
var _state_timer: float = 0.0
var _turn_timer: float = 0.0
var _hit_done: bool = false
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
	current_health = max_health
	_home_x = global_position.x
	hitbox_area.monitoring = false
	hitbox_area.body_entered.connect(_on_hitbox_body_entered)
	detection_area.body_entered.connect(_on_detection_body_entered)
	anim_sprite.animation_finished.connect(_on_animation_finished)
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
	match current_state:
		State.PATROL: _process_patrol()
		State.APPROACH: _process_approach(delta)
		State.ATTACK: _process_attack(delta)
		State.STAGGER: _process_stagger(delta)
	move_and_slide()


## Kalkan şu an kaldırık mı? (sersemken ve ölüyken iner)
func is_shield_up() -> bool:
	return not is_dead and current_state != State.STAGGER


## Verilen dünya konumu muhafızın kalkan tarafında mı?
func is_position_in_front(world_position: Vector2) -> bool:
	return signf(world_position.x - global_position.x) == float(direction)


func _process_patrol() -> void:
	if _is_target_valid() and _distance_to_target() <= detection_range:
		current_state = State.APPROACH
		return
	var leash_reached: bool = patrol_radius > 0.0 and (global_position.x - _home_x) * float(direction) > patrol_radius
	if is_on_floor() and (leash_reached or GroundProbe.has_wall(self, float(direction) * 22.0) or not GroundProbe.has_floor(self, float(direction) * 22.0)):
		direction = -direction
		_update_facing()
	velocity.x = float(direction) * speed
	_play_if_idle(&"walk")


func _process_approach(delta: float) -> void:
	if not _is_target_valid() or _distance_to_target() > detection_range * 1.4:
		_target_node = null
		_turn_timer = 0.0
		current_state = State.PATROL
		return
	var offset_x: float = _target_node.global_position.x - global_position.x
	var target_dir: int = 1 if offset_x >= 0.0 else -1
	if target_dir != direction:
		# Hedef arkada: gecikmeli dönüş (arkadan saldırı açıklığı)
		velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
		_play_if_idle(&"idle")
		_turn_timer += delta
		if _turn_timer >= turn_delay:
			_turn_timer = 0.0
			direction = target_dir
			_update_facing()
		return
	_turn_timer = 0.0
	if absf(offset_x) <= attack_range and _attack_timer <= 0.0:
		_start_attack()
		return
	var can_advance: bool = GroundProbe.has_floor(self, float(direction) * 22.0) and not GroundProbe.has_wall(self, float(direction) * 22.0)
	if absf(offset_x) > attack_range * 0.7 and can_advance:
		velocity.x = move_toward(velocity.x, float(direction) * chase_speed, 400.0 * delta)
		_play_if_idle(&"walk")
	else:
		velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
		_play_if_idle(&"idle")


func _start_attack() -> void:
	current_state = State.ATTACK
	_state_timer = 0.0
	_hit_done = false
	velocity.x = 0.0
	anim_sprite.play(&"attack")


func _process_attack(delta: float) -> void:
	_state_timer += delta
	velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
	var active: bool = _state_timer >= attack_windup and _state_timer < attack_windup + attack_active
	if active and not _hit_done:
		_hit_done = true
		hitbox_area.set_deferred("monitoring", true)
	elif not active and hitbox_area.monitoring:
		hitbox_area.set_deferred("monitoring", false)
	if _state_timer >= attack_windup + attack_active + attack_recovery:
		_attack_timer = attack_cooldown
		current_state = State.APPROACH


func _process_stagger(delta: float) -> void:
	_state_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
	if _state_timer <= 0.0:
		current_state = State.APPROACH if _is_target_valid() else State.PATROL


## source: saldıranın düğümü (Node2D) veya dünya konumu (Vector2); bilinmiyorsa null.
func take_damage(amount: int, source: Variant = null) -> void:
	if is_dead:
		return
	var applied: int = maxi(1, amount)
	var blocked: bool = false
	var source_position: Variant = _source_position(source)
	if source_position != null and is_shield_up() and is_position_in_front(source_position):
		blocked = true
		applied = maxi(1, int(round(float(applied) * (1.0 - front_damage_reduction))))
	elif source_position != null and not is_position_in_front(source_position):
		applied = maxi(1, int(round(float(applied) * rear_damage_multiplier)))
	current_health = clampi(current_health - applied, 0, max_health)
	_update_health_bar()
	if current_health <= 0:
		_die()
		return
	if blocked:
		attack_blocked.emit(applied, maxi(1, amount))
		_flash(Color(1.5, 1.5, 1.7))
		if current_state != State.ATTACK:
			anim_sprite.play(&"block")
	else:
		_flash(Color(2.4, 0.5, 0.5))
		if current_state != State.STAGGER:
			velocity.x = -float(direction) * 120.0 * (1.0 - knockback_resistance)


## Duruşu kırılınca veya saldırısı savuşturulunca kalkanı iner (Story 2D-127 / 2D-128)
func on_parried(duration: float = 0.9) -> void:
	if is_dead:
		return
	hitbox_area.set_deferred("monitoring", false)
	# Zaten sersemse süreler üst üste binmez, uzun olan geçerli kalır
	var remaining: float = _state_timer if current_state == State.STAGGER else 0.0
	current_state = State.STAGGER
	_state_timer = maxf(remaining, duration)
	velocity.x = 0.0
	anim_sprite.play(&"hurt")


func _die() -> void:
	is_dead = true
	current_state = State.DEAD
	hitbox_area.set_deferred("monitoring", false)
	collision_layer = 0
	anim_sprite.play(&"death")
	enemy_died.emit(self)
	var codex: Node = get_node_or_null("/root/CodexManager")
	if codex and codex.has_method("record_kill"):
		codex.record_kill(CODEX_ID)
	var tween: Tween = create_tween()
	tween.tween_interval(1.8)
	tween.tween_property(self, "modulate:a", 0.0, 0.5)
	tween.tween_callback(queue_free)


func _source_position(source: Variant) -> Variant:
	if source is Vector2:
		return source if (source as Vector2).is_finite() else null
	if source is Node2D and is_instance_valid(source):
		return (source as Node2D).global_position
	return null


func _flash(color: Color) -> void:
	var tween: Tween = create_tween()
	tween.tween_property(visual_node, "modulate", color, 0.05)
	tween.tween_property(visual_node, "modulate", Color.WHITE, 0.12)


## Tek seferlik animasyon (kalkanla karşılama, saldırı, sersemleme) oynarken döngüyü başlatmaz
func _play_if_idle(animation: StringName) -> void:
	if anim_sprite.animation in [&"block", &"attack", &"hurt"] and anim_sprite.is_playing():
		return
	if anim_sprite.animation != animation or not anim_sprite.is_playing():
		anim_sprite.play(animation)


func _on_animation_finished() -> void:
	if not is_dead and anim_sprite.animation in [&"block", &"attack"]:
		anim_sprite.play(&"idle")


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
