## ===== C034-C036与C041真实命中、独立实体及死亡传播回归 =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## 延迟读取autoload。
var combat: Script = null ## 避免测试预编译时提前加载角色。
var catalog: Script = null ## 共享配置与参数。
var room: Node2D = null ## 暂停的真实战斗房。
var members: Array = [] ## 三名真实队员。

## autoload就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 汇总独立断言。
## 单项库存避免无关效果影响伤害。
func own(ids: Array[String]) -> void:
	state.collectibles.clear()
	for id: String in ids:
		state.collectibles[id] = 1

## 保持真实敌人受伤和死亡入口，放大生命便于多次命中。
func dummy(at: Vector2) -> Node2D:
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(enemy)
	enemy.global_position = at
	enemy.set("max_hp", 1000)
	enemy.set("current_hp", 1000.0)
	return enemy

## 调用正常扣血入口并返回实际损血。
func hit(enemy: Node, member: Node, damage: float = 1.0) -> float:
	var before: float = float(enemy.get("current_hp"))
	enemy.call("_take_damage", damage, member, &"direct", true)
	return before - float(enemy.get("current_hp"))

## 清除夹具敌人与独立效果，不触发真实击杀奖励。
func clear_targets() -> void:
	for node: Node in get_nodes_in_group(&"enemy") + get_nodes_in_group(&"collectible_effect"):
		node.queue_free()
	await process_frame

## 普通命中产生燃烧，定时法伤不递归，死亡传播只保留剩余时间。
func burn_cases() -> void:
	own(["C034"])
	var params: Dictionary = catalog.call("row", "C034")["effect_parameters"]
	var original: float = float(params["chance"])
	var enemy: Node2D = dummy(Vector2(400, 400))
	var neighbor: Node2D = dummy(Vector2(430, 400))
	var far: Node2D = dummy(Vector2(500, 400))
	params["chance"] = 0.0
	hit(enemy, members[0])
	check(combat.call("_effect", enemy, &"collectible_burn") == null, "failed chance roll applies no burn")
	params["chance"] = 1.0
	hit(enemy, members[0])
	var burn: Node = combat.call("_effect", enemy, &"collectible_burn")
	check(burn != null, "real attack applies burn")
	var hp: float = float(enemy.get("current_hp"))
	burn.call("_physics_process", 1.0)
	check(is_equal_approx(hp - float(enemy.get("current_hp")), 0.5), "burn deals configured spell tick")
	check(is_equal_approx(float(burn.get("left")), 2.0), "tick does not recursively refresh burn")
	hit(enemy, members[1])
	check(is_equal_approx(float(burn.get("left")), 3.0), "second role refreshes same burn")
	burn.set("left", 1.5)
	combat.call("apply_burn", neighbor, members[0], 2.0)
	hit(enemy, null, 2000.0)
	var transferred: Node = combat.call("_effect", neighbor, &"collectible_burn")
	check(transferred != null and is_equal_approx(float(transferred.get("left")), 3.5), "death extends nearby burning target by remaining time")
	check(combat.call("_effect", far, &"collectible_burn") == null, "spread respects radius")
	combat.call("apply_burn", neighbor, members[0], 20.0, true)
	check(is_equal_approx(float(transferred.get("left")), 6.0), "spread duration capped")
	var victim: Node2D = dummy(Vector2(430, 425))
	var victim_burn: Node = combat.call("_spawn_effect", victim, members[0], "burn", 3.0)
	victim.set("current_hp", 0.25)
	victim_burn.call("_physics_process", 1.0)
	check(victim.get("is_dead") == true, "burn kill uses real death lifecycle")
	check((victim.get("last_damage_source") as WeakRef).get_ref() == members[0], "burn kill preserves original actor attribution")
	params["chance"] = original
	await clear_targets()

## 真榴弹仅对已破防目标留雷；W/弑君者均能提前引爆，限时自动爆炸。
func mine_cases() -> void:
	own(["C035"])
	var params: Dictionary = catalog.call("row", "C035")["effect_parameters"]
	var original: float = float(params["chance"])
	params["chance"] = 1.0
	var enemy: Node2D = dummy(Vector2(400, 400))
	var grenade: Node2D = (load("res://scene/effects/skull_grenade.gd") as Script).new() as Node2D
	grenade.set("source", members[2])
	grenade.position = enemy.position
	room.add_child(grenade)
	grenade.call("_apply_explosion")
	check(combat.call("_effect", enemy, &"collectible_mine") == null, "unbroken enemy does not create mine")
	enemy.call("apply_defense_break", 1)
	grenade.call("_apply_explosion")
	var mine: Node = combat.call("_effect", enemy, &"collectible_mine")
	check(mine != null, "real grenade creates mine on broken target")
	var neighbor: Node2D = dummy(Vector2(420, 400))
	var before: float = float(neighbor.get("current_hp"))
	hit(enemy, members[0])
	check(mine.get("settled") == true and float(neighbor.get("current_hp")) < before, "W attack detonates real area damage")
	mine.call("detonate")
	check(is_equal_approx(before - float(neighbor.get("current_hp")), 1.5), "second detonation does not deal duplicate damage")
	await process_frame
	combat.call("on_grenade_hit", enemy, members[2], true)
	mine = combat.call("_effect", enemy, &"collectible_mine")
	hit(enemy, members[1])
	check(mine.get("settled") == true, "Kingslayer can trigger mine")
	await process_frame
	combat.call("on_grenade_hit", enemy, members[2], true)
	mine = combat.call("_effect", enemy, &"collectible_mine")
	mine.call("_physics_process", 2.1)
	check(mine.get("settled") == true, "mine automatically detonates at fuse expiry")
	await process_frame
	combat.call("on_grenade_hit", enemy, members[2], true)
	mine = combat.call("_effect", enemy, &"collectible_mine")
	hit(enemy, members[1], 2000.0)
	check(mine.get("settled") == true, "lethal teammate attack also triggers mine")
	var formation: Node2D = Node2D.new()
	room.add_child(formation)
	var last_enemy: Node2D = dummy(Vector2(600, 500))
	last_enemy.reparent(formation)
	combat.call("on_grenade_hit", last_enemy, members[2], true)
	var orphan: Node = combat.call("_effect", last_enemy, &"collectible_mine")
	check(orphan.get_parent() == room and (orphan as Node2D).global_position == last_enemy.global_position, "independent mine uses room and correct world position")
	formation.queue_free()
	await process_frame
	check(is_instance_valid(orphan) and not orphan.is_queued_for_deletion(), "mine survives last-member formation cleanup")
	params["chance"] = original
	grenade.queue_free()
	await clear_targets()

## 魔剑由主控生成，队友命中追击，过期与击中均正确清理。
func sword_cases() -> void:
	own(["C036"])
	var params: Dictionary = catalog.call("row", "C036")["effect_parameters"]
	var original: float = float(params["chance"])
	params["chance"] = 1.0
	var enemy: Node2D = dummy(Vector2(400, 400))
	state.squad_controlled_role = "w"
	hit(enemy, members[1])
	check(combat.call("_effect", enemy, &"collectible_sword") == null, "non-controlled actor cannot generate sword")
	hit(enemy, members[0])
	var sword: Node = combat.call("_effect", enemy, &"collectible_sword")
	check(sword != null and not bool(sword.get("launched")), "controlled hit creates waiting sword")
	sword.call("_physics_process", 0.1)
	hit(enemy, members[0])
	check(not bool(sword.get("launched")), "controlled actor cannot launch own sword")
	hit(enemy, members[2])
	check(sword.get("launched") == true, "teammate attack launches sword")
	var before: float = float(enemy.get("current_hp"))
	sword.call("_physics_process", 0.5)
	check(is_equal_approx(before - float(enemy.get("current_hp")), 1.5), "sword spell damage configured and does not recurse")
	check(sword.get("settled") == true, "sword only hits once")
	await process_frame
	combat.call("advance_target", enemy, 2.0)
	hit(enemy, members[0])
	sword = combat.call("_effect", enemy, &"collectible_sword")
	sword.call("_physics_process", 4.1)
	check(sword.is_queued_for_deletion(), "untriggered sword expires")
	await process_frame
	sword = combat.call("_spawn_effect", enemy, members[0], "sword", 0.001)
	(sword as Node2D).global_position = enemy.global_position + Vector2(7.0, 0.0)
	sword.call("launch")
	before = float(enemy.get("current_hp"))
	sword.call("_physics_process", 0.016)
	check(is_equal_approx(float(enemy.get("current_hp")), before), "expiry cannot borrow next frame movement to hit")
	params["chance"] = original
	await clear_targets()

## 集火必须三名真实队员，按敌人分开，易伤到期且独立伤害不计数。
func focus_cases() -> void:
	own(["C041"])
	var enemy: Node2D = dummy(Vector2(400, 400))
	var other: Node2D = dummy(Vector2(500, 400))
	hit(enemy, members[0])
	hit(enemy, members[0])
	hit(enemy, members[1])
	check(is_equal_approx(float(combat.call("vulnerability_multiplier", enemy)), 1.0), "repeat actor never substitutes third role")
	hit(other, members[2])
	check(is_equal_approx(float(combat.call("vulnerability_multiplier", enemy)), 1.0), "different targets do not share focus progress")
	check(is_equal_approx(hit(enemy, members[2]), 1.1), "third distinct actor activates 10 percent vulnerability")
	combat.call("begin_suppressed")
	check(is_equal_approx(hit(enemy, members[0]), 1.1), "suppressed damage gains vulnerability once")
	combat.call("end_suppressed")
	combat.call("advance_target", enemy, 2.1)
	check(is_equal_approx(hit(enemy, members[0]), 1.0), "focus expires with hit window")
	hit(enemy, members[1])
	combat.call("advance_target", enemy, 2.1)
	hit(enemy, members[2])
	check(is_equal_approx(float(combat.call("vulnerability_multiplier", enemy)), 1.0), "expired early hits cannot complete focus")
	await clear_targets()

## 实际房间提供角色/单例，结束后释放音频避免退出泄漏。
func _run() -> void:
	state = root.get_node("GameState")
	state.reset_run()
	catalog = load("res://scene/items/collectible_catalog.gd") as Script
	combat = load("res://scene/items/collectible_combat.gd") as Script
	room = (load("res://scene/chapter4/chapter4_normal_1.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for frame: int in range(8):
		await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	members = room.get_node("MainlineSquad").get("members")
	await clear_targets()
	await burn_cases()
	await mine_cases()
	await sword_cases()
	await focus_cases()
	await visual_attachment_cases()
	room.queue_free()
	await process_frame
	state.reset_run()
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("COLLECTIBLE_EXPANSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

## 验证真实敌人的效果实体挂载视觉脚本，不保存取景图片。
func visual_attachment_cases() -> void:
	var center: Vector2 = (members[0] as Node2D).global_position + Vector2(100, 0)
	var kinds: Array[String] = ["burn", "mine", "sword"]
	for index: int in range(kinds.size()):
		var enemy: Node2D = dummy(center + Vector2((index - 1) * 70, 0))
		var effect: Node = combat.call("_spawn_effect", enemy, members[0], kinds[index], 2.0)
		check(effect.get_child_count() == 1 and str(effect.get_child(0).get_script().resource_path).ends_with("collectible_effect_visual.gd"), "real entity owns Claude visual: " + kinds[index])
		effect.get_child(0).call("advance", 0.25)
	await process_frame
