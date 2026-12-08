extends Node2D

## res://scripts/hazards/miasma_cloud.gd
## Story 2D-142: Ghoul öldüğünde bıraktığı çürük sis (ölüm sonrası alan etkisi).
## Kurallar: her ölüm TEK bir bulut oluşturur; bulut `duration` saniye yaşar, `radius` içindeki
## oyuncuya `tick_interval` aralıkla `tick_damage` verir, toplam hasar `max_total_damage` ile
## sınırlıdır ve süre bitince kendini kaldırır. Düşmanlara ve müttefiklere dokunmaz.

const GROUP: StringName = &"miasma_cloud"
const SELF_PATH: String = "res://scripts/hazards/miasma_cloud.gd"

@export var duration: float = 2.0
@export var radius: float = 44.0
@export var tick_interval: float = 0.5
@export var tick_damage: int = 6
@export var max_total_damage: int = 18

var total_damage_dealt: int = 0
var _age: float = 0.0
var _tick_wait: float = 0.0
var _particles: CPUParticles2D = null


## Bulutu verilen dünya konumunda oluşturur. Ev sahibi sahnede değilse null döner.
static func spawn(host: Node, world_position: Vector2) -> Node2D:
	if not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var cloud: Node2D = (load(SELF_PATH) as GDScript).new()
	host.add_child(cloud)
	cloud.global_position = world_position
	return cloud


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 4
	_tick_wait = tick_interval # İlk hasar hemen değil: oyuncuya çekilme payı
	_particles = CPUParticles2D.new()
	_particles.amount = 22
	_particles.lifetime = 0.9
	_particles.preprocess = 0.3
	_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	_particles.emission_sphere_radius = radius * 0.6
	_particles.direction = Vector2.UP
	_particles.spread = 180.0
	_particles.gravity = Vector2(0.0, -14.0)
	_particles.initial_velocity_min = 6.0
	_particles.initial_velocity_max = 20.0
	_particles.scale_amount_min = 3.0
	_particles.scale_amount_max = 6.0
	_particles.color = Color(0.45, 0.12, 0.16, 0.55) # Vlad paletine uygun koyu kızıl çürük
	add_child(_particles)
	_particles.emitting = true


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= duration:
		_expire()
		return
	_tick_wait -= delta
	if _tick_wait <= 0.0 and total_damage_dealt < max_total_damage:
		_tick_wait = tick_interval
		_damage_players()


func _damage_players() -> void:
	for node: Node in get_tree().get_nodes_in_group("player"):
		if total_damage_dealt >= max_total_damage:
			return
		if not (node is Node2D) or not node.has_method("take_damage"):
			continue
		if global_position.distance_to((node as Node2D).global_position) > radius:
			continue
		var amount: int = mini(tick_damage, max_total_damage - total_damage_dealt)
		total_damage_dealt += amount
		node.take_damage(amount)


## Süre bitti: hasar durur, parçacıklar söner ve düğüm kaldırılır
func _expire() -> void:
	set_physics_process(false)
	remove_from_group(GROUP)
	if _particles:
		_particles.emitting = false
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.35)
	tween.tween_callback(queue_free)
