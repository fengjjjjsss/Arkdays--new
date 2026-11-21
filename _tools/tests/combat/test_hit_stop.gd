## ===== 卡肉：主控弑君者暴击轻停、处决重停；队友出手与无效命中不停 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 隔离房间，保持真实节点和资源。
var actor: Variant ## 弑君者。
var gs: Node ## 实际成长容器。
var hit_stop: Node ## 卡肉单例。


## 自动加载完成后开始测试。
func _initialize() -> void:
	_run.call_deferred()


## 生成真实敌人；只关闭自主移动、接触判定和死亡时的随机掉落。
func _enemy(position: Vector2, hp: float) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = position
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = hp
	enemy.max_hp = int(ceil(hp))
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	return enemy


## 按系列依次授予，保证生成数据与成长容器真实对接。
func _grant(series: String, maximum: int) -> void:
	for level: int in range(int(gs.call("get_effect_level", "kingslayer", series)) + 1, maximum + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(level))), "授予 " + series + str(level))


## 不依赖随机暴击命中概率，仅使真实攻击路径确定性暴击。
func _crit(enemy: Variant) -> void:
	actor.next_attack_crit_bonus = 2.0
	actor._attack_enemy(enemy)


## 清理测试敌人并让卡肉立即收尾，避免影响后续断言。
func _settle() -> void:
	actor._clear_prey()
	for node: Node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	hit_stop.call("release")
	await process_frame


## 顺序验证：非主控不停、主控暴击轻停、处决重停、叠请求取较长、结束即还原。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	hit_stop = root.get_node("HitStop")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	var actor_instance: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor_instance.set_script(load("res://scene/actors/squad_actor.gd"))
	actor = actor_instance
	actor.role_id = "kingslayer"
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	actor.set("execution_chain_hop_seconds", 0.0)
	_check(not bool(hit_stop.call("active")), "初始没有卡肉")
	_check(is_equal_approx(Engine.time_scale, 1.0), "初始时间倍率为1")

	## —— AI队友（非主控）暴击不动全局时间 ——
	actor.is_controlled = false
	var ai_target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	_crit(ai_target)
	_check(not bool(hit_stop.call("active")), "非主控弑君者暴击不卡肉")
	_check(is_equal_approx(Engine.time_scale, 1.0), "非主控暴击不改全局时间倍率")
	await _settle()

	## —— 主控暴击：轻微卡肉，约0.05秒 ——
	actor.is_controlled = true
	var crit_target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	_crit(crit_target)
	_check(bool(hit_stop.call("active")), "主控暴击触发卡肉")
	_check(Engine.time_scale < 1.0, "卡肉期间全局时间倍率被压低（%.2f）" % Engine.time_scale)
	var crit_left: float = float(hit_stop.call("remaining"))
	_check(crit_left > 0.0 and crit_left <= 0.06, "暴击卡肉约0.05秒（%.3f）" % crit_left)
	await create_timer(0.12, true, false, true).timeout
	_check(not bool(hit_stop.call("active")), "暴击卡肉自行结束")
	_check(is_equal_approx(Engine.time_scale, 1.0), "卡肉结束还原全局时间倍率")
	await _settle()

	## —— 处决：明显卡肉，明显长于暴击 ——
	_grant("ks_defense", 1)
	_grant("ks_wolf_fang", 3)
	var execution_target: Variant = _enemy(Vector2(80.0, 0.0), 200.0)
	execution_target.apply_defense_break(3)
	_crit(execution_target)
	var execution_left: float = float(hit_stop.call("remaining"))
	_check(bool(hit_stop.call("active")), "处决触发卡肉")
	_check(execution_left > crit_left, "处决卡肉明显长于暴击（%.3f > %.3f）" % [execution_left, crit_left])
	_check(execution_left <= 0.13, "处决卡肉约0.12秒（%.3f）" % execution_left)
	_check(not execution_target.is_dead and execution_target.defense_break_level() == 0, "处决真的落地（存活且破防清零）")
	await create_timer(0.2, true, false, true).timeout
	_check(not bool(hit_stop.call("active")) and is_equal_approx(Engine.time_scale, 1.0), "处决卡肉结束还原")

	## —— 同时到来的请求取较长的一段，不叠加 ——
	hit_stop.call("request", 0.1)
	var first_left: float = float(hit_stop.call("remaining"))
	hit_stop.call("request", 0.05)
	_check(float(hit_stop.call("remaining")) <= first_left + 0.01, "较短请求不延长正在进行的卡肉")
	hit_stop.call("request", 0.3)
	_check(float(hit_stop.call("remaining")) > first_left + 0.15, "更长的请求可以把卡肉延长")
	hit_stop.call("release")
	_check(is_equal_approx(Engine.time_scale, 1.0) and float(hit_stop.call("remaining")) <= 0.0, "手动结束立即还原")
	await _settle()

	## —— 主控非暴击、倒地状态都不卡肉 ——
	CombatRules.set_crit_disabled(true)
	var plain_target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	actor.next_attack_crit_bonus = 0.0
	actor._attack_enemy(plain_target)
	_check(not bool(hit_stop.call("active")), "主控普通命中不卡肉")
	CombatRules.set_crit_disabled(false)
	await _settle()
	actor.is_downed = true
	var down_target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	_crit(down_target)
	_check(not bool(hit_stop.call("active")), "倒地的主控不卡肉")
	actor.is_downed = false
	## —— 诊断与回归提速时不插入卡肉 ——
	Engine.time_scale = 4.0
	hit_stop.call("request", 0.1)
	_check(not bool(hit_stop.call("active")) and is_equal_approx(Engine.time_scale, 4.0), "非正常速度下不插入卡肉")
	Engine.time_scale = 1.0
	await _settle()
	_check(is_equal_approx(Engine.time_scale, 1.0), "全程结束后全局时间倍率仍为1")
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
	print("HIT_STOP_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	await create_timer(0.15).timeout
	quit(1 if failures > 0 else 0)
