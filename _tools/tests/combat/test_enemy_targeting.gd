## ===== 真实双人节点：路线/最近队员/动作锁/伤害归因/滚动威胁验证 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D
var _w: Node2D
var _k: Node2D

## autoload初始化之后加载真实训练场与角色。
func _initialize() -> void:
	call_deferred("_run")

## 真实断言汇总，不掩盖任何运行错误。
func _check(value: bool, message: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("TARGET_FAIL: " + message)

## 关闭输入/AI，保留真实碰撞体、武器与伤害函数。
func _run() -> void:
	await process_frame
	_room = (load("res://scene/squad_test.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_process(false)
	_room.set_physics_process(false)
	var members: Array = _room.get("members")
	_w = members[0] as Node2D
	_k = members[1] as Node2D
	for member: Node in members:
		member.set_physics_process(false)
		member.set("dev_invincible", true)
	for ai: Node in _room.get("_ais") as Array:
		ai.set_physics_process(false)
	var enemy: Node2D = _spawn("res://resources/enemies/common/enemy_basic.tscn")
	_w.position = Vector2(184, 104)
	_k.position = Vector2(248, 104)
	_check(enemy.call("_find_player") == _w, "普通敌人首次选最近存活队员")
	_check(is_equal_approx(float(enemy.get("_target_switch_left")), 5.0), "普通怪切人CD为5秒")
	_w.position = Vector2(248, 104)
	_k.position = Vector2(184, 104)
	enemy.call("_update_targeting", 4.9)
	_check(enemy.call("_find_player") == _w, "更近队员出现但CD未完仍不切换")
	enemy.call("_update_targeting", 0.11)
	_check(enemy.call("_find_player") == _k, "CD结束切到最近存活队员")
	enemy.set("_target_action_left", 1.0)
	enemy.set("_target_switch_left", 0.0)
	_w.position = Vector2(168, 104)
	_check(enemy.call("_find_player") == _k, "播放非移动动作时即使CD好也不切")
	_k.set("current_hp", 0)
	_check(enemy.call("_find_player") == null, "锁定目标倒地时动作内不会转向另一人")
	enemy.call("_update_targeting", 1.01)
	_check(enemy.call("_find_player") == _w, "动作完毕立即排除倒地成员")
	_k.set("current_hp", 4)
	var route: Array[Vector2] = [Vector2(232, 104)]
	enemy.set("patrol_points", route)
	enemy.set("patrol_index", 0)
	enemy.set("nav_mode", 1)
	_check(enemy.call("_get_nav_target_position") == route[0], "未走完路线时导航目标仍为检查点")
	_check(enemy.call("_find_player") == _w, "巡逻移动独立于瞄准最近队员")
	enemy.call("_advance_patrol_if_reached")
	_check(int(enemy.get("nav_mode")) == 1, "离检查点远时不会提前追逐")
	enemy.position = route[0]
	enemy.call("_advance_patrol_if_reached")
	_check(int(enemy.get("nav_mode")) == 0, "走完预设路线才进入追逐")
	enemy.queue_free()
	var caster: Node2D = _spawn("res://resources/enemies/common/enemy_ranged.tscn")
	caster.set("nav_mode", 1)
	caster.set("patrol_points", route)
	caster.set("patrol_index", 0)
	caster.set("_attack_cooldown", 0.0)
	_w.position = Vector2(200, 104)
	_k.position = Vector2(248, 104)
	caster.call("_update_attack", 0.1)
	_check(int(caster.get("_volley_remaining")) == 2, "仍在路线中也能对近队员启动射击")
	_check(int(caster.get("nav_mode")) == 1, "射击没有偷切为追逐模式")
	caster.set("_target_switch_left", 0.0)
	_w.position = Vector2(248, 104)
	_k.position = Vector2(176, 104)
	_check(caster.call("_find_player") == _w, "连射动作锁定原队员")
	caster.queue_free()
	await process_frame
	var boss: Node2D = _spawn("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn")
	await physics_frame
	_w.position = Vector2(216, 104)
	_k.position = Vector2(312, 104)
	_check(float(_w.call("estimate_threat_damage", boss.position, 2.0)) > 0.0, "W未来窗口存在可造成伤害")
	_check(boss.call("_find_player") == _w, "Boss首次按武器未来威胁选目标")
	_check(is_equal_approx(float(boss.get("_target_switch_left")), 4.0), "Boss切人CD为4秒")
	var hp: int = int(boss.get("current_hp"))
	var bullet: Node = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	bullet.set("damage", 7)
	bullet.call("set_damage_source", _k)
	_room.add_child(bullet)
	bullet.set_physics_process(false)
	bullet.call("hit_enemy", boss)
	_check(int(boss.get("current_hp")) == hp - 7, "真实子弹实际扣7HP")
	var events: Array = boss.get("_threat_events")
	_check(events.size() == 1 and (events[0]["source"] as WeakRef).get_ref() == _k and int(events[0]["amount"]) == 7, "实际子弹伤害归因原发射队员")
	_check(boss.call("_find_player") == _w, "更高已造成伤害仍受4秒CD限制")
	boss.set("_target_switch_left", 0.0)
	_check(boss.call("_find_player") == _k, "CD结束选择近期伤害加未来伤害最高队员")
	boss.set("_shoot_warning", 0.35)
	boss.set("_target_switch_left", 0.0)
	boss.call("_take_damage", 40, _w)
	_check(boss.call("_find_player") == _k, "碎骨射击前摇不会因受到更高威胁而换人")
	boss.set("_shoot_warning", 0.0)
	_check(boss.call("_find_player") == _w, "动作结束后按最高伤害威胁重选")
	boss.position = Vector2(128, 104)
	_w.position = Vector2(96, 104)
	await physics_frame
	var shot_hp: int = int(boss.get("current_hp"))
	_check(bool(_w.call("_spawn_bullet", Vector2.RIGHT)), "真实W射击函数生成带来源子弹")
	var actual_shot: Node = _room.get_children().back()
	actual_shot.set_physics_process(false)
	var shot_damage: int = int(actual_shot.get("damage"))
	actual_shot.call("_sweep_segment", _w.position, boss.position)
	var shot_event: Dictionary = (boss.get("_threat_events") as Array).back()
	_check(int(boss.get("current_hp")) == shot_hp - shot_damage and (shot_event["source"] as WeakRef).get_ref() == _w, "真实W枪口/射线命中归因W且按实际损失HP")
	_w.position = boss.position + Vector2(24, 0)
	var shockwave: Resource = load("res://resources/pickups/pickup_shockwave.tres") as Resource
	_w.call("_apply_shockwave", shockwave)
	var shock_event: Dictionary = (boss.get("_threat_events") as Array).back()
	_check((shock_event["source"] as WeakRef).get_ref() == _w and int(shock_event["amount"]) == int(shockwave.get("shockwave_damage")), "真实震荡弹范围伤害归因拾取队员")
	_k.position = boss.position - Vector2(30, 0)
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.set("is_controlled", true)
	_k.set("is_rescuing", false)
	_k.set("sprint_time_left", 0.0)
	var melee_hp: int = int(boss.get("current_hp"))
	_k.call("_resolve_slash")
	var melee_event: Dictionary = (boss.get("_threat_events") as Array).back()
	_check(int(boss.get("current_hp")) == melee_hp - 2, "真实弑君者扇形匕首扣2HP")
	_check((melee_event["source"] as WeakRef).get_ref() == _k and int(melee_event["amount"]) == 2, "真实匕首扣血归因弑君者")
	boss.call("_update_targeting", 2.01)
	_check((boss.get("_threat_events") as Array).is_empty(), "真实伤害事件2秒滑动窗口到期")
	boss.set("current_hp", 3)
	boss.call("_take_damage", 99, _k)
	var tail: Dictionary = (boss.get("_threat_events") as Array).back()
	_check(int(tail["amount"]) == 3, "过量伤害只计真实损失HP而非名义99")
	boss.queue_free()
	await process_frame
	var pompeii: Node2D = _spawn("res://resources/enemies/common/enemy_boss.tscn")
	_w.set("current_hp", 3)
	_k.set("current_hp", 4)
	_w.position = Vector2(216, 104)
	_k.position = Vector2(312, 104)
	_check(pompeii.call("_find_player") == _w, "庞贝也使用未来窗口威胁选择")
	pompeii.call("_take_damage", 20, _k)
	pompeii.set("_target_switch_left", 0.0)
	_check(pompeii.call("_find_player") == _k, "庞贝最近真实伤害归因生效")
	pompeii.set("_bombing", true)
	pompeii.call("_take_damage", 30, _w)
	pompeii.set("_target_switch_left", 0.0)
	_check(pompeii.call("_find_player") == _k, "庞贝轰炸整段禁止换人")
	pompeii.set("_bombing", false)
	_check(pompeii.call("_find_player") == _w, "庞贝轰炸结束按新威胁重选")
	pompeii.call("_play_head_dip")
	pompeii.call("_take_damage", 35, _k)
	pompeii.set("_target_switch_left", 0.0)
	_check(pompeii.call("_find_player") == _w, "庞贝头部射击动画禁止换人")
	pompeii.call("_update_targeting", 0.21)
	_check(pompeii.call("_find_player") == _k, "庞贝射击动作结束才换目标")
	_w.position = pompeii.position + Vector2(24, 0)
	_k.position = pompeii.position + Vector2(36, 0)
	_w.set("dev_invincible", false)
	_k.set("dev_invincible", false)
	_w.set("is_invincible", false)
	_k.set("is_invincible", false)
	_w.set("shield_cells", 0)
	_k.set("shield_cells", 0)
	_w.set("dodge_protection_left", 0.0)
	_k.set("dodge_protection_left", 0.0)
	_w.set("is_downed", false)
	_k.set("is_downed", false)
	_w.set("current_hp", 3)
	_k.set("current_hp", 4)
	pompeii.call("_boss_death_explosion")
	_check(is_equal_approx(float(_w.get("current_hp")), 1.5) and is_equal_approx(float(_k.get("current_hp")), 2.5), "庞贝死亡自爆对范围内所有存活队员造成现行1.5伤害")
	_room.queue_free()
	await process_frame
	for voice: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(voice as AudioStreamPlayer).stop()
		(voice as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	print("ENEMY_TARGETING_", "PASS" if _failures == 0 else "FAIL", ": checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)

## 生成真实敌人并关闭自动调度，用实际受击/技能/碰撞机制断言。
func _spawn(path: String) -> Node2D:
	var actor: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	_room.add_child(actor)
	actor.set_physics_process(false)
	actor.position = Vector2(160, 104)
	return actor