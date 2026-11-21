## ===== 弑君者背刺、血账和夜幕：真实朝向、命中、房间与翻滚回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 测试场地不触碰玩家档案。
var actor: Variant ## 正式弑君者角色。
var gs: Node ## 本局状态自动加载。

## 等待自动加载再运行。
func _initialize() -> void:
	_run.call_deferred()

## 使用正式成长入口逐级授予。
func _grant(series: String, maximum: int) -> void:
	for level: int in range(int(gs.call("get_effect_level", "kingslayer", series)) + 1, maximum + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(level))), "授予" + series + str(level))

## 构造真实角色，不让测试输入或AI推进。
func _member(role: String = "kingslayer") -> Variant:
	var result: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	result.set_script(load("res://scene/actors/squad_actor.gd"))
	result.role_id = role
	arena.add_child(result)
	result.set_physics_process(false)
	result.collision_layer = 0
	return result

## 固定高生命敌人，保留正式防御和状态。
func _enemy(point: Vector2, key: String = "enemy_basic") -> Variant:
	var result: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	result.position = point
	arena.add_child(result)
	result.set_physics_process(false)
	result.config = result.config.duplicate()
	result.config.defense = 0.0
	result.config.pickup_drop_chance = 0.0
	result.current_hp = 1000.0
	result.max_hp = 1000
	return result

## 无随机暴击的正式攻击入口。
func _attack(enemy: Variant) -> void:
	actor.next_attack_crit_bonus = -10.0
	actor._attack_enemy(enemy)

## 覆盖角色朝向、有效命中与状态清理。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = _member()
	actor.position = Vector2(100.0, 100.0)
	var enemy: Variant = _enemy(Vector2(120.0, 100.0))
	enemy.velocity = Vector2.RIGHT
	_check(actor.is_backstab_target(enemy), "向右移动的敌人背后在左边")
	actor.position = Vector2(140.0, 100.0)
	_check(not actor.is_backstab_target(enemy), "目标前方不算背刺")
	actor.position = Vector2(120.0, 80.0)
	_check(not actor.is_backstab_target(enemy), "目标侧面不算背刺")
	actor.position = Vector2(120.0, 100.0)
	_check(not actor.is_backstab_target(enemy), "重合不算背刺")
	actor.position = Vector2(100.0, 100.0)
	_grant("ks_backstab", 1)
	_check(is_equal_approx(actor.backstab_crit_bonus(enemy), 0.05), "背刺I额外5%暴击")
	_grant("ks_backstab", 2)
	_attack(enemy)
	_check(enemy.defense_break_level() == 0, "未破防目标不凭空施加破防")
	enemy.add_defense_break(1)
	_attack(enemy)
	_check(enemy.defense_break_level() == 2, "背刺II对已破防目标加1层")
	actor.position = Vector2(140.0, 100.0)
	_attack(enemy)
	_check(enemy.defense_break_level() == 2 and is_zero_approx(actor.backstab_crit_bonus(enemy)), "正面攻击不加层也不加暴击")
	actor.position = Vector2(100.0, 100.0)
	_grant("ks_backstab", 3)
	_check(is_equal_approx(actor.backstab_crit_bonus(enemy), 0.15), "背刺III暴击加成改15%")
	actor._deal_melee_damage(enemy, 1.0, true, true)
	_check(enemy.defense_break_level() == 3, "处决也继承背刺已破防升级")
	enemy.velocity = Vector2.ZERO
	enemy.animated_sprite.flip_h = true
	_check(not actor.is_backstab_target(enemy), "静止敌人朝左时左边是前方")
	enemy.animated_sprite.flip_h = false
	_check(actor.is_backstab_target(enemy), "静止敌人按实际sprite朝向判断")
	var boss: Variant = _enemy(Vector2(120.0, 100.0), "enemy_hoshiguma")
	boss.facing = Vector2.DOWN
	actor.position = Vector2(120.0, 80.0)
	_check(actor.is_backstab_target(boss), "Boss使用真实纵向朝向判定背刺")
	boss.facing = Vector2.UP
	_check(not actor.is_backstab_target(boss), "Boss转身后原位置不再背刺")
	boss.free()
	actor.position = Vector2(100.0, 100.0)
	_grant("ks_blood_ledger", 1)
	var base_radius: float = actor.get_attack_radius()
	var base_interval: float = actor.get_normal_attack_interval()
	var victim: Variant = _enemy(Vector2(200.0, 200.0))
	victim.is_dead = true
	actor.on_enemy_killed(victim, actor)
	_check(is_equal_approx(actor.blood_ledger_bonus(), 0.01), "本人击杀血账加1层")
	actor.on_enemy_killed(victim, actor)
	_check(is_equal_approx(actor.blood_ledger_bonus(), 0.01), "同一死亡事件不重复叠层")
	var ally: Variant = _member("w")
	for index: int in range(20):
		var target: Variant = _enemy(Vector2(400.0 + index * 30.0, 400.0))
		target.is_dead = true
		actor.on_enemy_killed(target, actor)
	_check(is_equal_approx(actor.blood_ledger_bonus(), 0.15), "血账累计最多15层")
	_check(is_equal_approx(actor.get_attack_radius(), base_radius * 1.15), "血账作用于真实攻击范围")
	_check(is_equal_approx(actor.get_normal_attack_interval(), base_interval / 1.15), "血账作用于真实攻击间隔")
	var saved: Dictionary = actor.capture_role_state()
	actor.restore_role_state(saved)
	_check(is_zero_approx(actor.blood_ledger_bonus()), "角色换房快照不携带血账")
	actor.on_enemy_killed(victim, ally)
	_check(is_zero_approx(actor.blood_ledger_bonus()), "队友击杀不叠血账")
	actor.on_enemy_killed(victim, actor)
	actor.reset_member()
	_check(is_zero_approx(actor.blood_ledger_bonus()), "重置清血账")
	_grant("ks_nightfall", 1)
	actor.position = Vector2(100.0, 100.0)
	enemy.position = Vector2(120.0, 100.0)
	enemy.apply_stealth(5.0)
	actor._nightfall_through_ids.clear()
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(not enemy.status.is_stealthed() and is_equal_approx(actor.status.stealth_time_left, 5.0), "夜幕按翻滚路径夺取敌人隐匿")
	ally.position = Vector2(120.0, 100.0)
	ally.apply_stealth(3.0)
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(not ally.status.is_stealthed() and is_equal_approx(actor.status.stealth_time_left, 5.0), "友军隐匿也可夺取且时长不叠加")
	ally.apply_stealth(8.0)
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(is_equal_approx(actor.status.stealth_time_left, 5.0) and ally.status.is_stealthed(), "同一次翻滚只处理同一单位一次")
	actor._nightfall_through_ids.clear()
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(is_equal_approx(actor.status.stealth_time_left, 8.0) and not ally.status.is_stealthed(), "再次翻滚夺取较长隐匿取最大剩余")
	ally.position = Vector2(120.0, 200.0)
	ally.apply_stealth(10.0)
	actor._nightfall_through_ids.clear()
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(is_equal_approx(actor.status.stealth_time_left, 8.0) and ally.status.is_stealthed(), "路径外单位不受影响")
	var support: Variant = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new()
	var support_data: Variant = (load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config("rhodes_melee").duplicate()
	support.configure(support_data, "friendly", null, Vector2.ZERO)
	arena.add_child(support)
	support.set_physics_process(false)
	support.position = Vector2(120.0, 100.0)
	support.apply_stealth(9.0)
	actor._nightfall_through_ids.clear()
	actor._check_nightfall_through(Vector2(100.0, 100.0), Vector2(140.0, 100.0))
	_check(not support.status.is_stealthed() and is_equal_approx(actor.status.stealth_time_left, 9.0), "支援单位不在enemy/player组仍可夺取隐匿")
	actor.status.clear()
	enemy.status.clear()
	enemy.apply_stealth(4.0)
	actor._nightfall_through_ids.clear()
	actor.dodge_charges = 2
	_check(actor.request_dodge(Vector2.RIGHT), "真实翻滚成功起步")
	actor.is_controlled = false
	actor.ai_move_input = Vector2.ZERO
	actor.ai_attack_dir = Vector2.ZERO
	actor.ai_attack_target = null
	actor.set_physics_process(true)
	for frame: int in range(30):
		await physics_frame
	actor.set_physics_process(false)
	_check(not enemy.status.is_stealthed() and actor.status.is_stealthed(), "真实物理帧翻滚穿过隐匿敌人夺取成功")
	print("KS_BACKSTAB_NIGHT checks=%d failures=%d" % [checks, failures])
	arena.queue_free()
	await process_frame
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	quit(1 if failures > 0 else 0)
