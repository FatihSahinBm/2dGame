extends SceneTree

## res://tools/bench_spawn_pooling.gd
## Story 2D-151: Mermi, hasar etiketi ve efektlerde nesne havuzlama gerekli mi? Ölçüm aracı.
## 1. Tekil maliyet: her tür için "oluştur + sahneye ekle + sil" ile "havuzdan al + geri ver"
##    sürelerini mikro saniye olarak ölçer.
## 2. Çatışma senaryosu: gerçek sahneler ve CombatVfx ile, gerçekçi tepe ve 10 kat stres
##    yoğunluğunda, havuzsuz ve havuzlu olarak kare sürelerini ölçer.
##
## Çalıştırma (2-dgame/ içinden):
##   godot --headless --path . --script res://tools/bench_spawn_pooling.gd   # işlemci maliyeti
##   godot --path . --script res://tools/bench_spawn_pooling.gd              # pencereli: gerçek kare süresi
## Sonuçların yorumu: qa/performance/2D-151_nesne_havuzlama.md

const CombatVfx = preload("res://scripts/effects/combat_vfx.gd")

const PROJECTILE_SCENES: Dictionary = {
	"cyber_energy_projectile": "res://scenes/projectiles/cyber_energy_projectile.tscn",
	"dark_magic_projectile": "res://scenes/projectiles/dark_magic_projectile.tscn",
	"flaming_arrow": "res://scenes/projectiles/flaming_arrow.tscn",
	"throwable_knife": "res://scenes/projectiles/throwable_knife.tscn",
	"throwable_torch": "res://scenes/projectiles/throwable_torch.tscn",
	"throwable_holy_water": "res://scenes/projectiles/throwable_holy_water.tscn",
	"vlad_spear_projectile": "res://scenes/projectiles/vlad_spear_projectile.tscn",
}
const MICRO_ITERATIONS: int = 1000
const SCENARIO_SECONDS: float = 6.0
const REPEATS: int = 2
const PHYSICS_TICK_USEC: float = 1000000.0 / 120.0

## Saniyedeki üretim sayıları. Gerçekçi tepe: 12 atıcı düşman (2 sn'de bir atış), oyuncunun
## saniyede ~3 vuruşunun her biri 5 hedefe iki hasar taraması -> 30 etiket, 15 kıvılcım.
const LOADS: Dictionary = {
	"gercekci_tepe": {"projectile": 6.0, "label": 30.0, "spark": 15.0},
	"stres_10x": {"projectile": 60.0, "label": 300.0, "spark": 150.0},
}
const LIFETIMES: Dictionary = {"projectile": 1.0, "label": 0.6, "spark": 0.4}

var _host: Node2D = null
var _frame_ms: PackedFloat32Array = PackedFloat32Array()
var _last_frame_usec: int = 0
var _results: Dictionary = {"micro": {}, "scenario": {}}


func _initialize() -> void:
	await process_frame
	_host = Node2D.new()
	root.add_child(_host)
	process_frame.connect(_on_process_frame)
	print("\n=== ÖLÇÜM: Nesne Havuzlama Gerekli mi? (2D-151) | görüntü sunucusu: %s ===" % DisplayServer.get_name())

	print("\n-- 1. Tekil maliyet (µs, %d tekrar ortalaması) --" % MICRO_ITERATIONS)
	print("%-28s %10s %10s %10s %10s" % ["tür", "oluştur", "sil", "havuz", "kazanç"])
	for type_name: String in PROJECTILE_SCENES:
		var scene: PackedScene = load(PROJECTILE_SCENES[type_name]) as PackedScene
		_micro(type_name, func() -> Node: return _add(scene.instantiate()), _reuse_projectile)
	_micro("hasar_etiketi", func() -> Node: return CombatVfx.spawn_damage_number(_host, Vector2.ZERO, 25), func(node: Node, acquire: bool) -> void: _reuse_label(node, acquire, false))
	_micro("vurus_kivilcimi", func() -> Node: return CombatVfx.spawn(_host, Vector2.ZERO, "spark"), _reuse_spark)

	print("\n-- 2. Çatışma senaryosu (%.0f sn, 120 fizik karesi/sn) --" % SCENARIO_SECONDS)
	print("%-16s %-9s %9s %11s %9s %9s %9s %9s %8s" % ["yük", "yöntem", "üretim/sn", "maliyet ms/sn", "bütçe %", "kare ort", "kare p99", "kare maks", "düğüm"])
	await _scenario("stres_10x", false, 0) # Isınma: ilk çizim, yazı tipi ve parçacık hazırlıkları ölçüme karışmasın
	for repeat: int in range(1, REPEATS + 1):
		for load_name: String in LOADS:
			for pooled: bool in [false, true]:
				await _scenario(load_name, pooled, repeat)

	print("\nRESULT_JSON: " + JSON.stringify(_results))
	quit(0)


func _add(node: Node) -> Node:
	_host.add_child(node)
	return node


# --- 1. Tekil maliyet --------------------------------------------------------

func _micro(type_name: String, create: Callable, reuse: Callable) -> void:
	for i: int in range(50): # Isınma
		(create.call() as Node).free()
	var create_usec: int = 0
	var free_usec: int = 0
	for i: int in range(MICRO_ITERATIONS):
		var t0: int = Time.get_ticks_usec()
		var node: Node = create.call()
		var t1: int = Time.get_ticks_usec()
		node.free()
		create_usec += t1 - t0
		free_usec += Time.get_ticks_usec() - t1
	var pooled: Node = create.call()
	var t2: int = Time.get_ticks_usec()
	for i: int in range(MICRO_ITERATIONS):
		reuse.call(pooled, false) # geri ver
		reuse.call(pooled, true)  # yeniden al
	var reuse_usec: int = Time.get_ticks_usec() - t2
	pooled.free()
	var n: float = float(MICRO_ITERATIONS)
	var row: Dictionary = {"create": create_usec / n, "free": free_usec / n, "pooled": reuse_usec / n}
	row["saving"] = float(row["create"]) + float(row["free"]) - float(row["pooled"])
	_results["micro"][type_name] = row
	print("%-28s %10.1f %10.1f %10.1f %10.1f" % [type_name, row["create"], row["free"], row["pooled"], row["saving"]])


## Havuzun en ucuz biçimi: düğüm sahnede kalır; geri verilince gizlenir ve işlemesi durur,
## alınınca durumu sıfırlanıp yeniden etkinleşir. (Gerçek bir havuz bundan ucuz olamaz.)
func _reuse_projectile(node: Node, acquire: bool) -> void:
	var projectile: Area2D = node as Area2D
	projectile.visible = acquire
	projectile.set_physics_process(acquire)
	projectile.monitoring = acquire
	projectile.monitorable = acquire
	if acquire:
		projectile.global_position = Vector2.ZERO
		projectile.rotation = 0.0
		projectile.modulate = Color.WHITE
		for property: String in ["direction", "velocity"]:
			if property in projectile:
				projectile.set(property, Vector2.RIGHT)
		for property: String in ["is_reflected", "is_bursting", "is_spent", "is_stuck"]:
			if property in projectile:
				projectile.set(property, false)
		if "_time_alive" in projectile:
			projectile.set("_time_alive", 0.0)


func _reuse_label(node: Node, acquire: bool, keep_tween: bool = true) -> void:
	var label: Label = node as Label
	label.visible = acquire
	if acquire:
		label.text = "-25"
		label.modulate = Color.WHITE
		label.global_position = Vector2(-10.0, -56.0)
		var tween: Tween = label.create_tween().set_parallel(true)
		tween.tween_property(label, "global_position:y", label.global_position.y - 30.0, 0.6)
		tween.tween_property(label, "modulate:a", 0.0, 0.4).set_delay(0.2)
		if not keep_tween:
			tween.kill() # Ölçüm döngüsünde tween birikmesin; oluşturma maliyeti ölçüldü


func _reuse_spark(node: Node, acquire: bool) -> void:
	var particles: CPUParticles2D = node as CPUParticles2D
	particles.visible = acquire
	if acquire:
		particles.global_position = Vector2.ZERO
		particles.restart()
	else:
		particles.emitting = false


# --- 2. Çatışma senaryosu ----------------------------------------------------

func _scenario(load_name: String, pooled: bool, repeat: int) -> void:
	var seconds: float = SCENARIO_SECONDS if repeat > 0 else 2.0
	var rates: Dictionary = LOADS[load_name]
	var arrow_scene: PackedScene = load(PROJECTILE_SCENES["flaming_arrow"]) as PackedScene
	var debt: Dictionary = {"projectile": 0.0, "label": 0.0, "spark": 0.0}
	var idle: Dictionary = {"projectile": [], "label": [], "spark": []}
	var live: Array = [] # [düğüm, bitiş zamanı, tür]
	var spawned: int = 0
	var cost_usec: int = 0
	var peak_nodes: int = 0
	var live_sparks: int = 0
	var elapsed: float = 0.0
	await _frames(30)
	_frame_ms.clear()
	while elapsed < seconds:
		await physics_frame
		elapsed += 1.0 / 120.0
		var t0: int = Time.get_ticks_usec()
		# Süresi dolanlar: havuzsuzda silinir, havuzluda geri verilir
		var index: int = 0
		while index < live.size():
			var entry: Array = live[index]
			if float(entry[1]) > elapsed:
				index += 1
				continue
			live.remove_at(index)
			var node: Node = entry[0] as Node
			if not is_instance_valid(node):
				continue
			if not pooled:
				node.queue_free()
			else:
				_reuse(str(entry[2]), node, false)
				(idle[entry[2]] as Array).append(node)
				live_sparks -= 1 if str(entry[2]) == "spark" else 0
		for kind: String in debt:
			debt[kind] = float(debt[kind]) + float(rates[kind]) / 120.0
			while float(debt[kind]) >= 1.0:
				debt[kind] = float(debt[kind]) - 1.0
				var position: Vector2 = Vector2(randf_range(100.0, 1100.0), randf_range(100.0, 600.0))
				if pooled and kind == "spark" and live_sparks >= CombatVfx.MAX_ACTIVE_EFFECTS:
					continue # CombatVfx ile aynı üst sınır
				var made: Node = _take(kind, pooled, idle[kind] as Array, arrow_scene, position)
				if made != null:
					spawned += 1
					# Havuzsuz etiket ve kıvılcım kendi kendini siler; mermiyi senaryo siler
					if pooled or kind == "projectile":
						live.append([made, elapsed + float(LIFETIMES[kind]), kind])
						live_sparks += 1 if kind == "spark" else 0
		cost_usec += Time.get_ticks_usec() - t0
		peak_nodes = maxi(peak_nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	var sorted_ms: PackedFloat32Array = _frame_ms.duplicate()
	sorted_ms.sort()
	var average: float = 0.0
	for value: float in sorted_ms:
		average += value
	average /= maxf(1.0, float(sorted_ms.size()))
	var p99: float = sorted_ms[int(float(sorted_ms.size() - 1) * 0.99)] if not sorted_ms.is_empty() else 0.0
	var cost_ms_per_sec: float = cost_usec / 1000.0 / seconds
	var row: Dictionary = {
		"spawns_per_sec": spawned / seconds, "cost_ms_per_sec": cost_ms_per_sec,
		"budget_pct": cost_ms_per_sec / 10.0, "frame_avg_ms": average, "frame_p99_ms": p99,
		"frame_max_ms": sorted_ms[sorted_ms.size() - 1] if not sorted_ms.is_empty() else 0.0, "peak_nodes": peak_nodes,
	}
	var method: String = "havuzlu" if pooled else "havuzsuz"
	if repeat > 0:
		_results["scenario"]["%s/%s/%d" % [load_name, method, repeat]] = row
		print("%-16s %-9s %9.0f %11.2f %9.3f %9.3f %9.3f %9.3f %8d" % [load_name, method, row["spawns_per_sec"], cost_ms_per_sec, row["budget_pct"], average, p99, row["frame_max_ms"], peak_nodes])
	for entry: Array in live:
		if is_instance_valid(entry[0]):
			(entry[0] as Node).queue_free()
	for kind: String in idle:
		for node: Node in idle[kind]:
			if is_instance_valid(node):
				node.queue_free()
	await _frames(90) # Kendi kendini silen etiket ve efektler bitsin


func _take(kind: String, pooled: bool, idle_nodes: Array, arrow_scene: PackedScene, position: Vector2) -> Node:
	if pooled:
		while not idle_nodes.is_empty():
			var reused: Node = idle_nodes.pop_back() as Node
			if is_instance_valid(reused):
				_reuse(kind, reused, true)
				reused.set("global_position", position)
				return reused
	var node: Node = null
	match kind:
		"projectile":
			node = _add(arrow_scene.instantiate())
			node.call("setup", position, Vector2.RIGHT)
		"label":
			node = _new_pooled_label(position) if pooled else CombatVfx.spawn_damage_number(_host, position, 25)
		"spark":
			node = _new_pooled_spark(position) if pooled else CombatVfx.spawn(_host, position, "spark")
	return node


## Havuz için etiket: CombatVfx ile aynı görünüm, ama kendini silen tween olmadan
func _new_pooled_label(position: Vector2) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	label.z_index = CombatVfx.EFFECT_Z + 1
	_host.add_child(label)
	_reuse_label(label, true)
	label.global_position = position
	return label


## Havuz için kıvılcım: CombatVfx "spark" şablonu, ama kendini silen zamanlayıcı olmadan
func _new_pooled_spark(position: Vector2) -> CPUParticles2D:
	var config: Dictionary = CombatVfx.TEMPLATES["spark"] as Dictionary
	var particles: CPUParticles2D = CPUParticles2D.new()
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = int(config["amount"])
	particles.lifetime = float(config["lifetime"])
	particles.spread = float(config["spread"])
	particles.initial_velocity_min = float((config["speed"] as Array)[0])
	particles.initial_velocity_max = float((config["speed"] as Array)[1])
	particles.gravity = Vector2(0.0, float(config["gravity"]))
	particles.color = config["color"] as Color
	particles.z_index = CombatVfx.EFFECT_Z
	_host.add_child(particles)
	particles.global_position = position
	particles.emitting = true
	return particles


func _reuse(kind: String, node: Node, acquire: bool) -> void:
	({"projectile": _reuse_projectile, "label": _reuse_label, "spark": _reuse_spark}[kind] as Callable).call(node, acquire)


func _frames(count: int) -> void:
	for i: int in range(count):
		await physics_frame


func _on_process_frame() -> void:
	var now: int = Time.get_ticks_usec()
	if _last_frame_usec != 0:
		_frame_ms.append((now - _last_frame_usec) / 1000.0)
	_last_frame_usec = now
