extends RefCounted

## res://scripts/components/ground_probe.gd
## Story 2D-142: Düşmanların "önümde zemin var mı / duvar var mı" sorguları.
## Yalnızca dünya geometrisi sayılır (çarpışma katmanı 1); oyuncu ve diğer karakter gövdeleri
## aynı katmanda olsa da zemin veya duvar kabul edilmez.

const WORLD_MASK: int = 1
const MAX_SKIPPED_BODIES: int = 4


## Gövdenin ayak hizasından offset_x kadar ötedeki noktanın altında zemin var mı?
static func has_floor(body: CharacterBody2D, offset_x: float, depth: float = 44.0) -> bool:
	var from: Vector2 = body.global_position + Vector2(offset_x, -12.0)
	return hits_world(body, from, from + Vector2(0.0, depth))


## Gövde ile offset_x kadar ötesi arasında (göğüs hizasında) duvar var mı?
static func has_wall(body: CharacterBody2D, offset_x: float, height: float = -20.0) -> bool:
	var from: Vector2 = body.global_position + Vector2(0.0, height)
	return hits_world(body, from, from + Vector2(offset_x, 0.0))


static func hits_world(body: CharacterBody2D, from: Vector2, to: Vector2) -> bool:
	if not body.is_inside_tree() or body.get_world_2d() == null:
		return false
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, WORLD_MASK)
	var excluded: Array[RID] = [body.get_rid()]
	for attempt: int in range(MAX_SKIPPED_BODIES):
		query.exclude = excluded
		var hit: Dictionary = body.get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return false
		if not (hit["collider"] is CharacterBody2D):
			return true
		excluded.append(hit["rid"])
	return false
