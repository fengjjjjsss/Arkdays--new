## ===== 第四章按兵种小池：覆盖全部现行道具、实际死亡掉落与来源边界 =====
extends "res://_tools/tests/support/test_harness.gd"
var room: Node2D
var battle: Node
var catalog: Script
var gs: Node

const EXPECTED_CHANCES: Dictionary = {"police_melee":0.08,"police_ranged":0.08,"rhodes_melee":0.10,"rhodes_defender":0.10,"rhodes_sniper":0.10,"rhodes_caster":0.10,"yaoguai":0.03,"weilong":0.14,"arts_master":0.14,"armored_car":0.23,"helicopter":0.26,"rhodes_elite":0.23}

## 单例和资源就绪后执行。
func _initialize() -> void:
	_run.call_deferred()

## 失败不提前中断，完整输出证据。
## 生成真实编队演员，沿用动画、死亡与掉落的完整接线。
func actor(key: String, team: String = "enemy") -> Node2D:
	var template: String = "support_placeholder" if team == "support" else "weak_squad_rhodes3"
	var unit: Node = battle.call("_spawn_unit",template,team,Vector2(144,86),"","",[key])
	return unit.get("members")[0] as Node2D

## 逐兵种冻结范围与稀疏度，每个现有道具至少有一个真实敌人来源。
func pool_cases() -> void:
	var coverage: Dictionary = {}
	var keys: Array[String] = ["police_melee","police_ranged","rhodes_melee","rhodes_defender","rhodes_sniper","rhodes_caster","yaoguai","weilong","arts_master","armored_car","helicopter","rhodes_elite"]
	for key: String in keys:
		var config: Resource = catalog.call("actor_config",key)
		var drops: Array = config.get("pickup_drop_configs")
		var weights: Array = config.get("pickup_drop_weights")
		check(drops.size() >= 2 and drops.size() <= 3,"two to three authored drops: "+key)
		check(weights.size() == drops.size(),"explicit weights aligned: "+key)
		var probability: float = float(config.get("pickup_drop_chance"))
		check(probability > 0.0 and probability <= 0.26,"conservative per-enemy chance: "+key)
		check(is_equal_approx(probability, float(EXPECTED_CHANCES[key])),"exact authored chance: "+key)
		var allowed: Dictionary = {}
		for index: int in range(drops.size()):
			var drop: Resource = drops[index]
			check(drop != null and float(weights[index]) > 0.0,"valid positive weighted pickup: "+key)
			allowed[drop.resource_path] = true
			coverage[drop.resource_path] = true
		var source: Node = actor(key)
		var rolled: Dictionary = {}
		for roll: int in range(500):
			var drop: Resource = source.call("_roll_drop_config")
			if drop != null:
				rolled[drop.resource_path] = true
		check(rolled.size() == allowed.size(),"every configured category can roll: "+key)
		for path: String in rolled:
			check(allowed.has(path),"never inherits unrelated global category: "+key)
	for filename: String in DirAccess.get_files_at("res://resources/pickups"):
		if filename.begins_with("pickup_") and filename.ends_with(".tres"):
			check(coverage.has("res://resources/pickups/"+filename),"existing pickup has fourth-floor enemy source: "+filename)
	check(coverage.size() == 13,"covers all thirteen current pickup resources")
	var ordinary: Resource = catalog.call("actor_config","rhodes_melee")
	var before: Array = ordinary.get("pickup_drop_configs").duplicate()
	var elite: Resource = catalog.call("actor_config","rhodes_elite")
	check(ordinary.get("pickup_drop_configs") == before and ordinary.get("pickup_drop_configs") != elite.get("pickup_drop_configs"),"elite pool does not mutate shared ordinary resource")
	var aircraft: Resource = catalog.call("actor_config","helicopter")
	var spiral: int = -1
	var beacon: int = -1
	for index: int in range(aircraft.get("pickup_drop_configs").size()):
		var drop: Resource = aircraft.get("pickup_drop_configs")[index]
		if int(drop.get("pickup_type")) == 2:
			spiral = index
		if int(drop.get("pickup_type")) == 12:
			beacon = index
	check(spiral >= 0 and beacon >= 0 and is_equal_approx(float(aircraft.get("pickup_drop_weights")[spiral]),float(aircraft.get("pickup_drop_weights")[beacon])),"beacon and ultimate share rare weight on aircraft")

## 真掉落入口一次只生成一件；稀疏判定不会在无加成时变为每敌必掉。
func spawn_cases() -> void:
	var source: Node = actor("police_melee")
	var before: Array = []
	var spawned: int = 0
	seed(71603)
	for attempt: int in range(250):
		before = room.get_children()
		source.call("_try_drop_pickup")
		var created: int = 0
		for child: Node in room.get_children():
			if child.get_script() == load("res://scene/items/pickup.gd") and not before.has(child):
				created += 1
				spawned += 1
				check(child.get("config") in source.get("config").get("pickup_drop_configs"),"actual scene item belongs to that enemy")
				child.queue_free()
		check(created <= 1,"one basic item at most per enemy death without bonuses")
	check(spawned >= 5 and spawned <= 45,"ordinary actual drop frequency stays modest")
	var support: Node = actor("support_placeholder","support")
	var config: Resource = support.get("config").duplicate()
	config.set("pickup_drop_chance",1.0)
	support.set("config",config)
	var count: int = room.get_child_count()
	support.call("_try_drop_pickup")
	check(room.get_child_count() == count,"support never drops even with a forced positive pool")
	var legacy: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	room.add_child(legacy)
	var legacy_paths: Array = []
	for drop: Resource in legacy.get("config").get("pickup_drop_configs"):
		legacy_paths.append(drop.resource_path)
	for roll: int in range(300):
		var drop: Resource = legacy.call("_roll_drop_config")
		check(legacy_paths.has(drop.resource_path),"legacy enemy stays in its own authored pool even in chapter four")
	legacy.queue_free()

## 正式基础表期望量按资源统计；不计随机路线、反扑与玩家掉落加成。
func volume_case() -> void:
	var total: int = 0
	var expectation: float = 0.0
	var expected: float = 0.0
	var counts: Dictionary = {}
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter4_rooms.json")) as Dictionary
	for descriptor: Dictionary in registry["rooms"]:
		if str(descriptor["tier"]) not in ["normal","hard","extreme"]:
			continue
		var encounter: Resource = load(str(descriptor["encounter_path"]))
		for wave: Dictionary in encounter.get("waves"):
			for gate: String in wave["rosters"]:
				for roster: Array in wave["rosters"][gate]:
					for key: String in roster:
						total += 1
						counts[key] = int(counts.get(key,0)) + 1
						expected += float(EXPECTED_CHANCES.get(key, -1000.0))
						expectation += float(catalog.call("actor_config",key).get("pickup_drop_chance"))
	check(total == 1025,"authored base contains all 1025 scheduled enemies (lightest mid waves trimmed)")
	check(is_equal_approx(expectation, expected),"base expected drops equal independent per-kind probability contract")
	print("CHAPTER4_DROPS_COUNTS "+str(counts))
	print("CHAPTER4_DROPS_EXPECTED enemies=%d drops=%.2f old=%.2f" % [total,expectation,total*.22])

## 第五层复用兵种、精英车机和指挥官须继承同一掉率；堡垒固定补给保留。
func fifth_floor_cases() -> void:
	var fifth: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	for key: String in EXPECTED_CHANCES:
		var inherited: Resource = fifth.call("actor_config", key)
		check(is_equal_approx(float(inherited.get("pickup_drop_chance")), float(EXPECTED_CHANCES[key])), "fifth-floor shared rate: " + key)
	var dedicated: Dictionary = {"c5_bomber_elite":0.18,"c5_shelled_elite":0.18,"c5_hound_elite":0.13,"c5_police_mortar":0.13,"c5_armored_car_elite":0.23,"c5_helicopter_elite":0.26,"c5_rhodes_defender_elite":0.23}
	for key: String in dedicated:
		var config: Resource = fifth.call("actor_config", key)
		check(is_equal_approx(float(config.get("pickup_drop_chance")), float(dedicated[key])), "fifth-floor dedicated rate: " + key)
	for name: String in ["chapter5_fortress_steel", "chapter5_fortress_sandstone"]:
		var fortress: Resource = load(EnemyPaths.config_path(name))
		check(is_equal_approx(float(fortress.get("pickup_drop_chance")), 1.0), "fortress guaranteed drop: " + name)

## 第四、五层房间微调掉率，第五层医疗护盾权重上调，博士接管编队再减半：倍率逐层相乘，不改共享资源。
func floor_scale_cases() -> void:
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	var floor4_scale: float = float(rewards.call("pickup_drop_scale", 4))
	check(floor4_scale > 1.0 and floor4_scale <= 1.2 and float(rewards.call("pickup_drop_scale", 5)) > 1.0, "fourth and fifth floors carry only a slight drop boost")
	check(is_equal_approx(float(room.get_meta(&"pickup_drop_scale", 0.0)), floor4_scale), "fourth-floor room installs its drop scale while entering tree")
	var source: Node = actor("police_melee")
	check(is_equal_approx(float(source.call("_room_drop_scale")), floor4_scale), "enemy reads the room drop scale through its formation")
	var unit: Node = source.get_parent()
	unit.set_meta(&"pickup_drop_scale", float(rewards.call("takeover_drop_scale")))
	check(is_equal_approx(float(source.call("_room_drop_scale")), floor4_scale * 0.5), "doctor takeover formation halves on top of the room scale")
	unit.remove_meta(&"pickup_drop_scale")
	check((rewards.call("pickup_weight_scales", 4) as Dictionary).is_empty(), "fourth floor keeps authored pickup weights")
	var weights: Dictionary = rewards.call("pickup_weight_scales", 5)
	for kind: int in [3, 4, 9, 10]:
		check(float(weights.get(kind, 1.0)) > 1.0, "fifth floor favours heal and shield pickups: %d" % kind)
	var mixed: Node = actor("helicopter")
	var drops: Array = mixed.get("config").get("pickup_drop_configs")
	var baseline: Array[float] = []
	for index: int in range(drops.size()):
		baseline.append(float(mixed.call("_drop_weight_at", index)))
	room.set_meta(&"pickup_weight_scales", weights)
	for index: int in range(drops.size()):
		var expected: float = baseline[index] * float(weights.get(int(drops[index].get("pickup_type")), 1.0))
		check(is_equal_approx(float(mixed.call("_drop_weight_at", index)), expected), "fifth-floor weight scale applies per pickup type")
	room.set_meta(&"pickup_weight_scales", {})

## 清理全部真实资源后退出，退出码与引擎日志都要检查。
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	catalog = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	change_scene_to_file("res://scene/chapter4/chapter4_normal_1.tscn")
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(12):
		await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	battle = room.get_node("WaveSpawner")
	battle.set_process(false)
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	pool_cases()
	spawn_cases()
	volume_case()
	fifth_floor_cases()
	floor_scale_cases()
	current_scene = null
	room.queue_free()
	await process_frame
	room = null
	battle = null
	catalog = null
	gs.call("reset_run")
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	await create_timer(0.4,true,false,true).timeout
	print("CHAPTER4_DROPS_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
