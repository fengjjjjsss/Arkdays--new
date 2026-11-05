extends "res://_tools/tests/support/test_harness.gd"
## 延迟到autoload就绪。
func _initialize() -> void:
	call_deferred("_run")
## 验证实际可见字幕与实际扣血。
## 读取可见字幕。
func _caption(barks: Node, member: Node) -> String:
	var state: Dictionary = barks._states[member.get_instance_id()]
	return (state["label"] as Label).text if (state["label"] as Label).visible else ""
## 实际角色道具信号、伤害来源与阶段防御。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	change_scene_to_file("res://scene/squad_test.tscn")
	await scene_changed
	await process_frame
	current_scene.set_physics_process(false)
	for ai: Node in current_scene.get("_ais"):
		ai.set_physics_process(false)
	var members: Array = current_scene.get("members")
	var typed: Array[Node2D] = []
	for member: Node2D in members:
		typed.append(member)
		member.set_physics_process(false)
	var w: Node = typed[0] as Node
	var king: Node = typed[1] as Node
	var barks: Node = load("res://scene/squad/squad_barks.gd").new()
	current_scene.add_child(barks)
	barks.set_process(false)
	barks.bind_members(typed)
	barks.set_enabled(true)
	barks.common_bark_chance = 0.0
	barks.pickup_bark_chance = 1.0
	barks.explosion_bark_chance = 1.0
	var state_buff: PickupConfig = load("res://resources/pickups/pickup_spiral.tres") as PickupConfig
	w.apply_pickup(state_buff)
	_check(_caption(barks,w) == "喜欢我指甲 的颜色吗？", "状态强化在初始冷却也立即发言")
	king.apply_pickup(state_buff)
	_check(_caption(barks,king) == "小心烟雾" and _caption(barks,w).is_empty(), "队友强化立即专属回应且避免两字幕叠加")
	w.apply_pickup(state_buff)
	_check(_caption(barks,w) == "喜欢我指甲 的颜色吗？", "形态未结束再次拾取也保证发言")
	barks.bind_members(typed)
	barks.set_enabled(true)
	for state: Dictionary in barks._states.values():
		state["cooldown"] = 0.0
	w.shield_cells = 0
	w.is_invincible = false
	w.take_damage(1)
	barks._process(0.01)
	_check(_caption(barks,king).is_empty(), "普通关切可按低占比不触发")
	w.apply_pickup(load("res://resources/pickups/pickup_rapid.tres"))
	barks._process(0.01)
	_check(_caption(barks,w) == "哈~吉~马~路~哟~", "真实攻速拾取概率成功支路")
	barks.bind_members(typed)
	barks.set_enabled(true)
	for state: Dictionary in barks._states.values():
		state["cooldown"] = 0.0
	## 状态强化期间穿甲弹不叠加、留在地上，先结束上面的强化。
	king.set("sprint_time_left",0.0)
	king.apply_pickup(load("res://resources/pickups/pickup_pierce.tres"))
	barks._process(0.01)
	_check(_caption(barks,king) == "怨恨吧", "真实穿甲拾取概率成功支路")
	barks.bind_members(typed)
	barks.set_enabled(true)
	barks.pickup_bark_chance = 0.0
	w.apply_pickup(load("res://resources/pickups/pickup_rapid.tres"))
	barks._process(0.01)
	_check(_caption(barks,w).is_empty(), "攻速概率未触发支路")
	var enemy: Node = load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn").instantiate() as Node
	current_scene.add_child(enemy)
	enemy.set_physics_process(false)
	var hp: float = enemy.current_hp
	enemy._take_damage(1,w)
	_check(enemy.current_hp == hp-0.5 and (enemy.last_damage_source as WeakRef).get_ref() == w, "精英防御仍保底0.5伤害并记录真实来源")
	enemy._take_damage(3,w)
	_check(enemy.current_hp == hp-2.5, "精英防御每次减1并累计保底伤害")
	var skull: Node = load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn").instantiate() as Node
	current_scene.add_child(skull)
	skull.set_physics_process(false)
	_check(skull.get_defense() == 0, "碎骨一阶段无防御")
	skull._take_damage(ceilf(float(skull.max_hp)*0.35),w)
	_check(skull.get_defense() == 1, "碎骨二阶段开始防御1")
	hp = skull.current_hp
	skull._take_damage(3,w)
	_check(skull.current_hp == hp-2, "碎骨二阶段实际扣血减少1")
	skull._take_damage(999,w)
	_check(skull.get_defense() == 1, "碎骨三阶段保留防御1")
	barks.bind_members(typed)
	barks.set_enabled(true)
	for state: Dictionary in barks._states.values():
		state["cooldown"] = 0.0
	barks._watch_enemies()
	enemy._take_damage(999,w,&"explosion")
	enemy.queue_free()
	await process_frame
	barks._process(0.01)
	_check(_caption(barks,w) == "BOOM！！hhhhh~", "真实爆炸击杀触发修改后的W专属台词")
	barks.bind_members(typed)
	barks.set_enabled(true)
	var other: Node = load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn").instantiate() as Node
	current_scene.add_child(other)
	other.set_physics_process(false)
	barks._watch_enemies()
	other._take_damage(3,w)
	other._take_damage(999,null,&"explosion")
	other.queue_free()
	await process_frame
	barks._process(0.01)
	_check(_caption(barks,w).is_empty(), "无玩家来源的致命爆炸不归因较早枪击")
	barks.bind_members(typed)
	barks.set_enabled(true)
	barks.pickup_bark_chance = 1.0
	var bomber: Node2D = load("res://resources/enemies/common/enemy_bomber.tscn").instantiate() as Node2D
	var victim: Node2D = load("res://resources/enemies/common/enemy_basic.tscn").instantiate() as Node2D
	current_scene.add_child(bomber)
	current_scene.add_child(victim)
	bomber.position = Vector2(96,104)
	victim.position = Vector2(100,104)
	bomber.set_physics_process(false)
	victim.set_physics_process(false)
	victim.set("current_hp",1)
	for member: Node2D in typed:
		member.position = Vector2(300,240)
	await physics_frame
	await physics_frame
	await create_timer(0.1).timeout
	barks._watch_enemies()
	bomber.call("_take_damage",999,w)
	_check(victim.get("is_dead") == true, "真实自爆区域击败周围敌人")
	_check(victim.get("last_damage_kind") == &"explosion", "真实自爆传播爆炸类型")
	_check(victim.get("last_damage_source") != null and (victim.get("last_damage_source") as WeakRef).get_ref() == w, "真实连锁爆炸保留引爆者归因")
	victim.queue_free()
	await process_frame
	barks._process(0.01)
	_check(_caption(barks,w) == "BOOM！！hhhhh~", "击杀自爆怪引发爆炸击杀专属语音")
	barks.set_enabled(false)
	w.apply_pickup(state_buff)
	_check(_caption(barks,w).is_empty(), "关闭战斗字幕后强化不打断剧情")
	current_scene.queue_free()
	await process_frame
	for channel: Node in root.find_children("*","AudioStreamPlayer",true,false):
		channel.call("stop")
		channel.set("stream",null)
	await create_timer(0.3).timeout
	print("DAMAGE_BARKS_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL",checks,failures])
	quit(0 if failures == 0 else 1)
