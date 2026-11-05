extends "res://_tools/tests/support/test_harness.gd"


## 等待autoload初始化。
func _initialize() -> void:
	call_deferred("_run")

## 汇总真实扣血与实际动作起手。
## 挂载正式敌人，停止自主移动以隔离受击。
func _enemy(path: String, high_defense: bool = false) -> Node:
	var enemy: Node = (load(path) as PackedScene).instantiate() as Node
	if high_defense:
		var config: Resource = enemy.config
		var high_script: GDScript = GDScript.new()
		high_script.source_code = "extends \"res://resources/enemies/common/enemy.gd\"\n## 测试高防御保底。\nfunc get_defense() -> float:\n\treturn 5\n"
		_check(high_script.reload() == OK, "高防御测试脚本有效")
		enemy.set_script(high_script)
		enemy.config = config
	current_scene.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.position = Vector2(240, 160)
	return enemy

## 验证低/等/高防御保底、零攻击，以及碎骨实际阶段起手。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	change_scene_to_file("res://scene/squad_test.tscn")
	await scene_changed
	await process_frame
	current_scene.set_physics_process(false)
	for ai: Node in current_scene.get("_ais"):
		ai.set_physics_process(false)
	var members: Array = current_scene.get("members")
	var w: Node = members[0] as Node
	for member: Node in members:
		member.set_physics_process(false)
	w.position = Vector2(262, 160)
	var elite: Node = _enemy("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn")
	var hp: float = elite.current_hp
	elite._take_damage(3, w)
	_check(elite.current_hp == hp - 2, "低防御仍按攻击减防御扣血")
	hp = elite.current_hp
	elite._take_damage(1, w)
	_check(elite.current_hp == hp - 0.5, "等防御攻击保底0.5点")
	_check(elite._threat_events.back()["amount"] == 0.5, "威胁记录保底实际伤害")
	var armored: Node = _enemy("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn", true)
	hp = armored.current_hp
	armored._take_damage(2, w)
	_check(armored.get_defense() == 5 and armored.current_hp == hp - 0.5, "高防御攻击保底0.5点")
	hp = armored.current_hp
	var events: int = armored._threat_events.size()
	armored._take_damage(0, w)
	armored._take_damage(-2, w)
	_check(armored.current_hp == hp and armored._threat_events.size() == events, "零和负攻击不扣血且不增加威胁")
	var fractional: Node = _enemy("res://resources/enemies/common/enemy_basic.tscn")
	fractional.config = fractional.config.duplicate()
	fractional.current_hp = 10.0
	fractional.config.defense = 1.5
	hp = fractional.current_hp
	fractional._take_damage(3.0, w)
	_check(fractional.get_defense() == 1.5 and fractional.current_hp == hp - 1.5, "1.5防御保留半点，真实3点攻击扣1.5生命")
	fractional.config.defense = 2.5
	hp = fractional.current_hp
	fractional._take_damage(4.0, w)
	_check(fractional.get_defense() == 2.5 and fractional.current_hp == hp - 1.5, "2.5防御不截断，真实4点攻击扣1.5生命")
	fractional.apply_defense_break(1)
	_check(fractional.get_defense() == 1.5, "破防1从2.5防御扣减到1.5")
	fractional.apply_defense_break(4)
	_check(fractional.get_defense() == 0.0, "半点防御破防仍以下限0裁切")
	_check(elite.get_defense() == 1.0, "精英固定1防御保持不变")
	var expected: Dictionary = {
		"police_melee": [16, 1.0, 2.0], "police_ranged": [14, 1.5, 1.5],
		"rhodes_melee": [14, 2.0, 1.0], "rhodes_defender": [18, 1.0, 2.5],
		"rhodes_sniper": [12, 1.5, 0.0], "rhodes_caster": [14, 1.5, 0.0],
		"weilong": [16, 1.0, 1.0], "armored_car": [38, 1.0, 3.0],
		"helicopter": [54, 1.0, 3.0]
	}
	for kind: String in expected:
		var combat_config: EnemyConfig = (load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config(kind) as EnemyConfig
		var values: Array = expected[kind]
		_check(combat_config.max_hp == values[0] and combat_config.get("attack_damage") == values[1] and combat_config.defense == values[2], "第四章配置HP/攻击/防御: " + kind)
		_check(combat_config.touch_damage == 0.0 and not combat_config.scales_with_room_multiplier, "第四章配置零触碰/绝对HP: " + kind)
	for kind: String in ["weilong", "armored_car", "helicopter"]:
		var combat_config: Resource = (load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config(kind)
		_check(combat_config.get("shell_damage") == (2.5 if kind == "armored_car" else 2.0), "第四章载具炮弹独立伤害: " + kind)
	var skull: Node = _enemy("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn")
	skull.set("_melee_cd", 0.0)
	_check(not bool(skull.call("_try_begin_melee", w.global_position)), "一阶段贴身自主起手拒绝挥砍")
	skull.call("_begin_melee", w.global_position)
	_check(float(skull.get("_melee_warning")) == 0.0 and (skull.get("_hazards") as Array).is_empty(), "一阶段直接调用也无法创建挥砍伤害")
	skull.set("_attack_cd", 10.0)
	skull.set("_grenade_cd", 10.0)
	skull.call("_physics_process", 0.016)
	_check(float(skull.get("_melee_warning")) == 0.0, "一阶段正式AI贴身更新不挥砍")
	skull._take_damage(ceilf(float(skull.max_hp) * 0.35), w)
	_check(int(skull.get("_boss_phase")) == 1 and skull.get_defense() == 1, "血线正常转入有防御二阶段")
	hp = skull.current_hp
	skull._take_damage(1, w)
	_check(skull.current_hp == hp - 0.5, "碎骨二阶段1伤害攻击也可命中")
	skull.position = Vector2(240, 160)
	skull.set("_melee_cd", 0.0)
	_check(bool(skull.call("_try_begin_melee", w.global_position)), "二阶段贴身自主起手仍可挥砍")
	_check(float(skull.get("_melee_warning")) > 0.0 and (skull.get("_hazards") as Array).size() == 1, "二阶段创建真实扇形伤害预警")
	current_scene.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.3).timeout
	print("DEFENSE_PHASE_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
