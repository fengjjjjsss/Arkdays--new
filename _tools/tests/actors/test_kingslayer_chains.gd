## ===== 弑君者近战效果链：截击中断/令牌与裂伤跳伤/收割 =====
## 两组使用相同真实训练场、阶段保护替身和候选池夹具，逐组重建房间隔离效果。
## godot --headless --path . --script res://_tools/tests/actors/test_kingslayer_chains.gd
extends SceneTree

const STEP: float = 1.0 / 60.0 ## 固定帧长
const SPOT: Vector2 = Vector2(150, 104) ## 训练场空地中的敌人位置
const PROTECTED_SOURCE: String = "extends \"res://resources/enemies/common/enemy.gd\"\n\nvar protected_now: bool = false\n\nfunc is_centurion_invulnerable() -> bool:\n\treturn protected_now\n\nfunc _take_damage(amount: float, source: Player = null, damage_kind: StringName = &\"direct\", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:\n\tif protected_now:\n\t\treturn\n\tsuper._take_damage(amount, source, damage_kind, ignore_defense, defense_scale)\n"

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node2D = null
var _ks: Node2D = null
var _members: Array = []
var _shots: int = 0 ## 第四层武器实际释放的子弹/炮弹数
var _protected_script: GDScript = null
var _coverage: Array[String] = [] ## 实际支持清单（输出给交付报告）

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("KS_CHAINS_FAIL: " + label)

## 停止房间、AI 与全部角色自动帧；其余队员挪远，不被敌人选为目标。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
		actor.set("is_controlled", false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	for actor: Node in _members:
		if actor != _ks:
			(actor as Node2D).global_position = Vector2(-2000, -2000)

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 生成一个真实敌人（手动推进，不自行移动）；protected=true 时换成带阶段保护开关的替身。
func _spawn_basic(point: Vector2, hp: float = 100.0, protected: bool = false) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	if protected:
		var config: Resource = enemy.get("config") as Resource
		enemy.set_script(_protected_script)
		enemy.set("config", config)
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", int(maxf(hp, 1.0)))
	enemy.set("current_hp", hp)
	return enemy

## 生成旧版敌人（前三层），物理帧由测试手动推进。
func _spawn_named(key: String, point: Vector2 = SPOT) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", 999)
	enemy.set("current_hp", 999.0)
	return enemy

## 生成第四层敌方单位；单位物理停用，武器节点照常按帧运行。
func _spawn_c4(kind: String, point: Vector2 = SPOT) -> Node2D:
	var actor: Node2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var config: Resource = (catalog.call("actor_config", kind) as Resource).duplicate()
	config.set("max_hp", 999)
	actor.call("configure", config, "enemy", null, Vector2.ZERO)
	actor.position = point
	_room.add_child(actor)
	actor.set_physics_process(false)
	var weapon: Node = actor.get("weapon") as Node
	weapon.connect("shot_released", _on_shot)
	weapon.connect("shell_released", _on_shell)
	return actor

## 第四层子弹释放计数。
func _on_shot(_origin: Vector2, _direction: Vector2, _damage: float) -> void:
	_shots += 1

## 第四层炮弹释放计数。
func _on_shell(_point: Vector2, _flight: float, _damage: float) -> void:
	_shots += 1

## 阶段保护目标与裂伤组共用同一真实受伤替身。
func _spawn_protected(point: Vector2) -> Node2D:
	return _spawn_basic(point, 999.0, true)

## 让旧版敌人按自身逻辑进入准备：清空攻击冷却后推进它自己的物理帧，最多0.5秒。
func _prime(enemy: Node2D, ks_offset: Vector2) -> bool:
	_ks.global_position = enemy.global_position + ks_offset
	enemy.set("_cooldown", 0.0)
	for frame: int in range(30):
		enemy.call("_physics_process", STEP)
		if _windup(enemy) > 0.0:
			return true
	return false

## 旧版敌人的准备剩余时间；没有准备字段的兵种（旧远程连射）恒为0。
func _windup(enemy: Node) -> float:
	var value: Variant = enemy.get("_windup")
	return float(value) if value != null else 0.0

## 推进旧版敌人自身物理帧。
func _advance(enemy: Node2D, seconds: float) -> void:
	for frame: int in range(int(round(seconds / STEP))):
		if not is_instance_valid(enemy) or bool(enemy.get("is_dead")):
			return
		enemy.call("_physics_process", STEP)

## 让敌人与它的激光节点按真实物理帧同时推进 seconds 秒（两者各自计时，手动单步无法覆盖）。
func _real_time(enemy: Node2D, seconds: float) -> void:
	enemy.set_physics_process(true)
	await create_timer(seconds, true, true).timeout
	enemy.set_physics_process(false)
	var laser: Node = enemy.get("_laser") as Node
	if is_instance_valid(laser):
		laser.set_physics_process(false)

## 真实翻滚：从敌人左侧24px向右滚过；返回本次翻滚是否真的穿过了该敌人。
func _roll_through(enemy: Node2D) -> bool:
	_ks.global_position = enemy.global_position - Vector2(24, 0)
	_ks.set("dodge_charges", 2)
	_ks.set("dodge_time_left", 0.0)
	_ks.set("_attack_elapsed", -1.0)
	var started: bool = bool(_ks.call("request_dodge", Vector2.RIGHT))
	for frame: int in range(27):
		_ks.call("_physics_process", STEP)
	var ids: Dictionary = _ks.get("_roll_through_ids")
	return started and ids.has(enemy.get_instance_id())

## 敌方子弹数量（远程/施法的释放证据）。
func _enemy_bullets() -> int:
	return get_nodes_in_group(&"enemy_bullet").size()

## 数据与资格。
func _intercept_data() -> void:
	_check(EffectCatalog.levels_of("ks_intercept") == [1, 2, 3], "截击三级系列 ks_intercept")
	_check(int(EffectCatalog.rarity("ks_intercept", 1)) == 1 and int(EffectCatalog.rarity("ks_intercept", 2)) == 2 and int(EffectCatalog.rarity("ks_intercept", 3)) == 3, "稀有度 1 / 2 / 3")
	_check(is_equal_approx(EffectCatalog.stat("ks_intercept", 3, "intercept_cooldown"), 4.0) and is_equal_approx(EffectCatalog.stat("ks_intercept", 3, "intercept_damage_bonus"), 1.0) and is_equal_approx(EffectCatalog.stat("ks_intercept", 3, "intercept_windup_delay"), 1.0), "III 继承 I/II")
	var request: Dictionary = {"stage": "final", "chapter": 2, "pool_type": "build", "unlocked": {"w": false, "kingslayer": true, "skull": false}, "role_effects": {"kingslayer": {}}}
	_check(_ids(request).has("ks_intercept_1") and not _ids(request).has("ks_intercept_2"), "I 无跨系列前置；II 需 I")
	request["role_effects"] = {"kingslayer": {"ks_intercept": 2}}
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_check(_ids(request).has("ks_intercept_3"), "已有 II 可出 III")
	_gs.set("crisis_level", CrisisLevel.default_level())
	for path: String in ["res://resources/enemies/common/boss.gd", "res://resources/enemies/common/heisuo_boss.gd", "res://resources/enemies/common/chapter4_boss_actor.gd", "res://resources/enemies/sarkaz/sarkaz_centurion.gd", "res://resources/enemies/sarkaz/skullshatterer.gd"]:
		_check(not (load(path) as Script).source_code.contains("try_interrupt_basic_attack"), "Boss 不接入截击：%s" % path.get_file())

## 一个可打断兵种的完整断言：真实准备 → 翻滚穿过 → 取消、开始4秒、不重开、不释放。
func _assert_interruptible(key: String, ks_offset: Vector2, label: String) -> void:
	var enemy: Node2D = _spawn_named(key)
	_check(_prime(enemy, ks_offset), "%s：按自身逻辑进入普通攻击准备" % label)
	var successes: int = int(_ks.get("intercept_successes"))
	var bullets: int = _enemy_bullets()
	var children: int = _room.get_child_count()
	var hp: float = float(_ks.get("current_hp"))
	_check(_roll_through(enemy), "%s：真实翻滚穿过" % label)
	_check(int(_ks.get("intercept_successes")) == successes + 1 and is_zero_approx(float(enemy.get("_windup"))), "%s：准备被打断" % label)
	_check(is_equal_approx(float(enemy.get("intercept_cooldown_left")), 4.0), "%s：同敌4秒冷却在成功后开始" % label)
	_check(not bool(enemy.call("is_stunned")), "%s：截击不附带眩晕" % label)
	_ks.global_position = enemy.global_position + ks_offset
	_advance(enemy, 1.0)
	_check(is_zero_approx(float(enemy.get("_windup"))) and float(enemy.get("_cooldown")) > 0.0, "%s：进入原冷却，1秒内不重开同一攻击" % label)
	_check(_enemy_bullets() == bullets and _room.get_child_count() == children and is_equal_approx(float(_ks.get("current_hp")), hp), "%s：被打断的攻击没有释放子弹/炮弹/挥砍" % label)
	_coverage.append(label)
	enemy.free()

## 不适用兵种：有准备但已落地生效（暴徒预警）、自爆、或没有准备阶段。
func _assert_not_interruptible(key: String, ks_offset: Vector2, label: String, expect_windup: bool) -> void:
	var enemy: Node2D = _spawn_named(key)
	var primed: bool = _prime(enemy, ks_offset)
	_check(primed == expect_windup, "%s：准备状态符合预期（%s）" % [label, "有" if expect_windup else "无"])
	var successes: int = int(_ks.get("intercept_successes"))
	_roll_through(enemy)
	_check(int(_ks.get("intercept_successes")) == successes and is_zero_approx(float(enemy.get("intercept_cooldown_left"))), "%s：不适用，失败不启动冷却" % label)
	enemy.free()

## 截击I：前三层各类兵种、空闲/冷却、同敌4秒、多目标分别计。
func _intercept_level_one() -> void:
	var idle: Node2D = _spawn_named("enemy_sarkaz_blade")
	_roll_through(idle)
	_check(int(_ks.get("intercept_successes")) == 0, "未持有截击时穿过准备中的敌人无效果")
	idle.free()
	_check(bool(_gs.call("grant_effect", "ks_intercept_1")), "授予截击I")
	_assert_interruptible("enemy_reunion_caster", Vector2(-60, 0), "第二层术士施法蓄力")
	_assert_interruptible("enemy_sarkaz_blade", Vector2(-14, 0), "第三层刀兵挥砍")
	_assert_interruptible("enemy_sarkaz_greatsword", Vector2(-14, 0), "第三层大剑挥砍")
	_assert_interruptible("enemy_sarkaz_archer", Vector2(-60, 0), "第三层弓手")
	_assert_interruptible("enemy_sarkaz_caster", Vector2(-60, 0), "第三层术士激光预警")
	_assert_interruptible("enemy_sarkaz_mortar", Vector2(-60, 0), "第三层炮手")
	_assert_interruptible("enemy_drone_weilong", Vector2(-60, 0), "第三层WEILONG点射/投弹")
	_assert_not_interruptible("enemy_reunion_rioter", Vector2(-20, 0), "第二层暴徒重击（预警已落地）", true)
	_assert_not_interruptible("enemy_drone_baoling", Vector2(-20, 0), "第三层BAOLING自爆", true)
	_assert_not_interruptible("enemy_ranged", Vector2(-60, 0), "旧远程连射（无准备阶段）", false)
	_assert_not_interruptible("enemy_reunion_soldier", Vector2(-14, 0), "第二层士兵（接触伤害）", false)
	## 空闲与冷却中的敌人不能成功
	var count: int = int(_ks.get("intercept_successes"))
	_check(count == 7, "七类可打断兵种全部成功")
	var blade: Node2D = _spawn_named("enemy_sarkaz_blade")
	_roll_through(blade)
	_check(int(_ks.get("intercept_successes")) == count and is_zero_approx(float(blade.get("intercept_cooldown_left"))), "空闲敌人：失败且不启动冷却")
	## 同敌4秒冷却、到期后再成功
	_prime(blade, Vector2(-14, 0))
	_roll_through(blade)
	_check(int(_ks.get("intercept_successes")) == count + 1, "首次成功")
	_prime(blade, Vector2(-14, 0))
	_roll_through(blade)
	_check(int(_ks.get("intercept_successes")) == count + 1 and _windup(blade) > 0.0, "4秒内同一目标再次准备：不能打断")
	blade.call("_update_effect_states", 4.0)
	_roll_through(blade)
	_check(int(_ks.get("intercept_successes")) == count + 2, "冷却到期后可再次打断")
	count += 2
	## 回归：减攻速后准备倒计时比激光慢——激光已进入扫射就算已释放，不能取消
	var slowed: Node2D = _spawn_named("enemy_sarkaz_caster", SPOT + Vector2(0, -30))
	slowed.call("apply_effect_speed", &"probe_slow", 1.0, 0.5, 10.0)
	_check(_prime(slowed, Vector2(-60, 0)), "减攻速术士进入准备")
	var laser: Node2D = slowed.get("_laser") as Node2D
	await _real_time(slowed, 0.85)
	_check(is_instance_valid(laser) and bool(laser.call("is_released")) and _windup(slowed) > 0.0, "激光已开火而施法者准备倒计时尚未归零")
	_roll_through(slowed)
	_check(int(_ks.get("intercept_successes")) == count and is_instance_valid(laser) and not laser.is_queued_for_deletion(), "已开火的激光不被截击取消")
	slowed.free()
	if is_instance_valid(laser):
		laser.queue_free()
	## 反向：加攻速后准备倒计时先归零、激光仍在无害预警——尚未释放，可以取消
	var hasty: Node2D = _spawn_named("enemy_sarkaz_caster", SPOT + Vector2(0, -30))
	hasty.call("apply_effect_speed", &"probe_fast", 1.0, 2.0, 10.0)
	_check(_prime(hasty, Vector2(-60, 0)), "加攻速术士进入准备")
	var warning: Node2D = hasty.get("_laser") as Node2D
	await _real_time(hasty, 0.5)
	_check(is_instance_valid(warning) and not bool(warning.call("is_released")) and is_zero_approx(_windup(hasty)), "准备已归零但激光仍在预警")
	_roll_through(hasty)
	_check(int(_ks.get("intercept_successes")) == count + 1 and warning.is_queued_for_deletion(), "仍在预警的激光可被截击取消")
	count += 1
	hasty.free()
	## 多目标分别计：两名准备中的刀兵一滚两次成功
	blade.free()
	var left: Node2D = _spawn_named("enemy_sarkaz_blade", SPOT)
	var right: Node2D = _spawn_named("enemy_sarkaz_blade", SPOT + Vector2(10, 0))
	_check(_prime(left, Vector2(-14, 0)) and _prime(right, Vector2(-14, 0)), "两名刀兵都进入准备")
	_ks.global_position = left.global_position - Vector2(24, 0)
	_ks.set("dodge_charges", 2)
	_ks.call("request_dodge", Vector2.RIGHT)
	for frame: int in range(27):
		_ks.call("_physics_process", STEP)
	_check(int(_ks.get("intercept_successes")) == count + 2, "一次翻滚穿过两名准备中的敌人：各自成功一次")
	left.free()
	right.free()

## 清掉前面兵种已经射出的飞行物，避免真实时间等待时误伤弑君者。
func _clear_projectiles() -> void:
	for node: Node in get_nodes_in_group(&"enemy_bullet"):
		node.queue_free()
	for node: Node in _room.get_children():
		if node is Node2D and not (node is CollisionObject2D) and node.get_script() != null and str((node.get_script() as Script).resource_path).contains("shell"):
			node.queue_free()

## 第四层：步兵近战/远程、载具首发后不取消、III 延长准备。
func _chapter_four() -> void:
	_clear_projectiles()
	await process_frame
	for kind: String in ["police_melee", "police_ranged"]:
		var actor: Node2D = _spawn_c4(kind)
		_ks.global_position = actor.global_position - Vector2(16, 0)
		actor.call("perform_attack", _ks)
		var weapon: Node = actor.get("weapon") as Node
		_check(bool(weapon.call("busy")) and not bool(weapon.get("_started")), "第四层%s：起手进入准备" % kind)
		_shots = 0
		var hp: float = float(_ks.get("current_hp"))
		var successes: int = int(_ks.get("intercept_successes"))
		_roll_through(actor)
		_check(int(_ks.get("intercept_successes")) == successes + 1 and not bool(weapon.call("busy")), "第四层%s：准备被取消" % kind)
		_ks.global_position = actor.global_position - Vector2(16, 0)
		await create_timer(1.0, true, true).timeout
		_check(_shots == 0 and is_equal_approx(float(_ks.get("current_hp")), hp), "第四层%s：取消后不释放" % kind)
		_coverage.append("第四层" + kind)
		actor.free()
	## 载具：首发之前可以取消
	var early: Node2D = _spawn_c4("armored_car", SPOT + Vector2(0, -30))
	_ks.global_position = early.global_position - Vector2(60, 0)
	early.call("perform_attack", _ks)
	_shots = 0
	var successes_early: int = int(_ks.get("intercept_successes"))
	_roll_through(early)
	_ks.global_position = early.global_position - Vector2(60, 0)
	await create_timer(1.0, true, true).timeout
	_check(int(_ks.get("intercept_successes")) == successes_early + 1 and _shots == 0, "装甲车首发前翻滚穿过：取消本轮，不开火")
	_coverage.append("第四层装甲车（首发前）")
	early.free()
	## 载具：首发之后同轮其余点射不因截击清空
	var car: Node2D = _spawn_c4("armored_car", SPOT + Vector2(0, -30))
	_ks.global_position = car.global_position - Vector2(60, 0)
	car.call("perform_attack", _ks)
	_shots = 0
	var waited: float = 0.0
	while _shots == 0 and waited < 4.0:
		await physics_frame
		waited += STEP
	var car_weapon: Node = car.get("weapon") as Node
	_check(_shots >= 1 and bool(car_weapon.get("_started")) and bool(car_weapon.call("busy")), "装甲车首发已释放、同轮尚未结束")
	var successes_car: int = int(_ks.get("intercept_successes"))
	_roll_through(car)
	_check(int(_ks.get("intercept_successes")) == successes_car and bool(car_weapon.call("busy")), "首发后翻滚穿过：不取消同轮")
	var after_first: int = _shots
	_ks.global_position = car.global_position - Vector2(60, 0)
	await create_timer(2.0, true, true).timeout
	_check(_shots > after_first, "同轮剩余点射继续释放")
	car.free()

## 截击II：令牌只给下一次实际受理的近战+1，多目标只加一次，无敌不消费，3秒到期。
func _intercept_level_two() -> void:
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(_gs.call("grant_effect", "ks_intercept_2")), "授予截击II")
	_gs.set("crisis_level", CrisisLevel.default_level())
	var blade: Node2D = _spawn_named("enemy_sarkaz_blade")
	_prime(blade, Vector2(-14, 0))
	_roll_through(blade)
	_check(float(_ks.get("intercept_bonus_left")) > 2.5 and is_equal_approx(float(_ks.get("intercept_bonus_damage")), 1.0), "成功后获得3秒近战+1令牌")
	blade.free()
	_ks.set("ai_allow_melee", true)
	var guarded: Node2D = _spawn_protected(_ks.global_position + Vector2(16, 0))
	guarded.set("protected_now", true)
	_ks.set("_attack_cooldown", 0.0)
	for frame: int in range(20):
		_ks.call("_physics_process", STEP)
	_check(float(_ks.get("intercept_bonus_left")) > 0.0, "无敌目标拒绝命中时不消费令牌")
	guarded.free()
	var first: Node2D = _spawn_named("enemy_basic", _ks.global_position + Vector2(16, 0))
	var second: Node2D = _spawn_named("enemy_basic", _ks.global_position + Vector2(18, 2))
	var base: float = float(first.call("resolve_received_damage", float(_ks.call("get_attack_damage"))))
	var boosted: float = float(first.call("resolve_received_damage", float(_ks.call("get_attack_damage")) + 1.0))
	var total_before: float = float(first.get("current_hp")) + float(second.get("current_hp"))
	_ks.set("_attack_cooldown", 0.0)
	_ks.set("_attack_elapsed", -1.0)
	for frame: int in range(12):
		_ks.call("_physics_process", STEP)
	var lost: float = total_before - float(first.get("current_hp")) - float(second.get("current_hp"))
	_check(is_equal_approx(lost, base + boosted), "一刀命中两人：只有第一个合法目标+1（%.2f）" % lost)
	_check(is_zero_approx(float(_ks.get("intercept_bonus_left"))), "令牌已消费")
	## 到期
	_ks.set("intercept_bonus_left", 3.0)
	_ks.set("intercept_bonus_damage", 1.0)
	_ks.set("ai_allow_melee", false)
	for frame: int in range(int(round(3.1 / STEP))):
		_ks.call("_physics_process", STEP)
	_check(is_zero_approx(float(_ks.get("intercept_bonus_left"))), "3秒后令牌到期")
	_ks.set("ai_allow_melee", true)
	var hp: float = float(first.get("current_hp"))
	second.free()
	_ks.set("_attack_cooldown", 0.0)
	_ks.set("_attack_elapsed", -1.0)
	for frame: int in range(12):
		_ks.call("_physics_process", STEP)
	_check(is_equal_approx(hp - float(first.get("current_hp")), base), "到期后近战不再+1")
	_ks.set("ai_allow_melee", false)
	first.free()

## 截击III：下一次普通攻击准备+1秒，只延长一次、不累计；与绕袭III晕眩并存。
func _intercept_level_three() -> void:
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(_gs.call("grant_effect", "ks_intercept_3")), "授予截击III")
	_gs.set("crisis_level", CrisisLevel.default_level())
	var caster: Node2D = _spawn_named("enemy_reunion_caster")
	_prime(caster, Vector2(-60, 0))
	_roll_through(caster)
	caster.call("_update_effect_states", 4.0)
	_check(_prime(caster, Vector2(-60, 0)) and is_equal_approx(float(caster.get("_windup")), 1.65), "下一次施法准备 0.65+1 秒")
	caster.set("_windup", 0.0)
	_check(_prime(caster, Vector2(-60, 0)) and is_equal_approx(float(caster.get("_windup")), 0.65), "标记只消费一次，之后恢复原准备时长")
	caster.call("mark_next_windup_delay", 1.0)
	caster.call("mark_next_windup_delay", 1.0)
	_check(is_equal_approx(float(caster.call("consume_windup_delay")), 1.0), "多次标记只刷新一份，不累计")
	caster.free()
	var sarkaz_caster: Node2D = _spawn_named("enemy_sarkaz_caster")
	_prime(sarkaz_caster, Vector2(-60, 0))
	_roll_through(sarkaz_caster)
	sarkaz_caster.call("_update_effect_states", 4.0)
	sarkaz_caster.set("_cooldown", 0.0)
	_check(_prime(sarkaz_caster, Vector2(-60, 0)) and is_equal_approx(float(sarkaz_caster.get("_windup")), 1.7), "第三层术士准备 0.7+1 秒")
	var laser: Node = sarkaz_caster.get("_laser") as Node
	_check(is_instance_valid(laser) and is_equal_approx(float(laser.get("warning_duration")), 1.7), "激光无害预警同步延长，不改扫射时长")
	sarkaz_caster.free()
	## 第四层：起手前额外等待1秒
	var police: Node2D = _spawn_c4("police_ranged")
	_ks.global_position = police.global_position - Vector2(16, 0)
	police.call("perform_attack", _ks)
	_roll_through(police)
	police.call("_update_effect_states", 4.0)
	police.set("_attack_left", 0.0)
	_ks.global_position = police.global_position - Vector2(16, 0)
	police.call("perform_attack", _ks)
	var weapon: Node = police.get("weapon") as Node
	_check(is_equal_approx(float(weapon.get("_delay_left")), 1.0) and not bool(weapon.get("_waiting")), "第四层：下一轮起手动画前多等1秒")
	police.free()
	## 与绕袭III并存：截击成功不抹去眩晕；空闲敌人截击失败也不影响眩晕
	for level: int in [1, 2, 3]:
		_gs.call("grant_effect", "ks_raid_%d" % level)
	var blade: Node2D = _spawn_named("enemy_sarkaz_blade")
	_prime(blade, Vector2(-14, 0))
	var successes: int = int(_ks.get("intercept_successes"))
	_roll_through(blade)
	_check(int(_ks.get("intercept_successes")) == successes + 1 and bool(blade.call("is_stunned")), "绕袭III：截击成功且照常晕眩")
	blade.free()
	var calm: Node2D = _spawn_named("enemy_sarkaz_blade")
	_roll_through(calm)
	_check(int(_ks.get("intercept_successes")) == successes + 1 and bool(calm.call("is_stunned")) and is_zero_approx(float(calm.get("intercept_cooldown_left"))), "绕袭III：截击失败不影响既有晕眩，也不启动截击冷却")
	calm.free()

## 立即释放敌人，保证下一段只有指定近战目标。
func _despawn(enemies: Array) -> void:
	for value: Variant in enemies:
		var enemy: Node = value as Node
		if is_instance_valid(enemy):
			enemy.free()

## 生命值。
func _hp(enemy: Node) -> float:
	return float(enemy.get("current_hp"))

## 尚未结算的流血跳点。
func _ticks(enemy: Node) -> int:
	return int(enemy.get("bleed_ticks_left"))

## 让弑君者真实自动挥刀直到 target 收到一次伤害回执（或超时）；返回该次扣血量。
func _swing_until_hit(target: Node, max_seconds: float = 1.5) -> float:
	_ks.set("_attack_cooldown", 0.0)
	_ks.set("_attack_elapsed", -1.0)
	var receipt: int = int(target.get("damage_receipt_serial"))
	var before: float = _hp(target)
	var frames: int = int(round(max_seconds / STEP))
	for frame: int in range(frames):
		_ks.call("_physics_process", STEP)
		if int(target.get("damage_receipt_serial")) != receipt or bool(target.get("is_dead")):
			break
	_ks.set("_attack_elapsed", -1.0)
	return before - _hp(target)

## 只推进敌人效果状态（流血/冷却），与敌人物理帧里的同一入口。
func _tick(enemy: Node, seconds: float, delta: float = STEP) -> void:
	var frames: int = int(round(seconds / delta))
	for frame: int in range(frames):
		enemy.call("_update_effect_states", delta)

## 弑君者一次普通直接近战命中的期望扣血（另加 bonus 原始攻击值）。
func _melee(enemy: Node, bonus: float = 0.0) -> float:
	return float(enemy.call("resolve_received_damage", float(_ks.call("get_attack_damage")) + bonus))

## 数据、资格与第四层门槛。
func _laceration_data() -> void:
	_check(EffectCatalog.levels_of("ks_laceration") == [1, 2, 3], "裂伤三级系列 ks_laceration")
	_check(int(EffectCatalog.rarity("ks_laceration", 1)) == 1 and int(EffectCatalog.rarity("ks_laceration", 2)) == 2 and int(EffectCatalog.rarity("ks_laceration", 3)) == 4, "稀有度 1 / 2 / 4")
	_check(is_equal_approx(EffectCatalog.stat("ks_laceration", 1, "bleed_seconds"), 3.0) and is_equal_approx(EffectCatalog.stat("ks_laceration", 2, "bleed_seconds"), 5.0) and is_equal_approx(EffectCatalog.stat("ks_laceration", 3, "bleed_seconds"), 5.0), "流血 3 / 5 / 5 秒（III 保留 II）")
	_check(is_equal_approx(EffectCatalog.stat("ks_laceration", 3, "bleed_melee_bonus"), 0.5) and is_equal_approx(EffectCatalog.stat("ks_laceration", 3, "bleed_harvest_cooldown"), 2.0), "III 保留近战+0.5，收割每敌2秒")
	var request: Dictionary = {"stage": "final", "chapter": 2, "pool_type": "build", "unlocked": {"w": false, "kingslayer": true, "skull": false}, "role_effects": {"kingslayer": {}}}
	_check(_ids(request).has("ks_laceration_1") and not _ids(request).has("ks_laceration_2"), "I 不要求狼牙/暴击/藏品；II 需 I")
	request["role_effects"] = {"kingslayer": {"ks_laceration": 2}}
	request["pool_type"] = "high_build"
	request["lv4_enabled"] = true
	for chapter: int in [1, 2, 3]:
		request["chapter"] = chapter
		_check(not _ids(request).has("ks_laceration_3"), "第%d层即使开启高阶也不出裂伤III" % chapter)
	request["chapter"] = 4
	_check(_ids(request).has("ks_laceration_3"), "第四层高阶池可出裂伤III")
	request["lv4_enabled"] = false
	_check(_ids(request).has("ks_laceration_3"), "第四层起不带Lv4资格的池子同样可出裂伤III")
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	_check(int(rewards.call("floor_max_rarity", 3)) == 3 and not bool(rewards.call("effect_allowed_for_floor", "ks_laceration_3", 3)), "前三层保底/商店/工坊的层级上限拦截稀有度4")
	_check(bool(rewards.call("effect_allowed_for_floor", "ks_laceration_3", 4)), "第四层层级上限放行")
	_check(not bool(_gs.call("grant_effect", "ks_laceration_2")), "不能跳过 I 直接获得 II")
	_check(str(EffectCatalog.level_row("ks_laceration", 1).get("description", "")).length() <= 30, "玩家正文为短描述")

## 裂伤I：三跳0.5、跳完移除、防御/法抗不影响、大 delta 不丢跳。
func _laceration_level_one() -> void:
	_check(bool(_gs.call("grant_effect", "ks_laceration_1")), "授予裂伤I")
	var enemy: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	var first: float = _swing_until_hit(enemy)
	_check(is_equal_approx(first, _melee(enemy)), "首刀伤害无加成")
	_check(_ticks(enemy) == 3 and enemy.get_node_or_null("BleedMark") != null, "首刀施加3跳流血并显示伤口标记")
	var hp: float = _hp(enemy)
	_tick(enemy, 0.95)
	_check(is_equal_approx(_hp(enemy), hp), "第1秒前不跳")
	_tick(enemy, 0.1)
	_check(is_equal_approx(_hp(enemy), hp - 0.5), "第1秒跳0.5")
	_tick(enemy, 2.0)
	_check(is_equal_approx(_hp(enemy), hp - 1.5) and _ticks(enemy) == 0, "I 共三跳 1.5")
	await process_frame
	_check(enemy.get_node_or_null("BleedMark") == null, "跳完移除标记")
	## 高防/法抗不影响每跳；大 delta 一次跨两跳不丢不多
	var config: Resource = (enemy.get("config") as Resource).duplicate()
	config.set("defense", 4.0)
	config.set("magic_resistance", 4.0)
	enemy.set("config", config)
	enemy.call("apply_bleed", _ks, 3.0, 0.5)
	hp = _hp(enemy)
	enemy.call("_update_effect_states", 2.5)
	_check(is_equal_approx(_hp(enemy), hp - 1.0) and _ticks(enemy) == 1, "大delta 2.5秒结算恰好两跳；防御4/法抗4下每跳仍0.5")
	enemy.call("_update_effect_states", 5.0)
	_check(is_equal_approx(_hp(enemy), hp - 1.5) and _ticks(enemy) == 0, "剩余一跳结算后不多跳")
	_despawn([enemy])

## 裂伤II：5跳、刷新保留节拍、II 只对命中前已流血的目标+0.5、真实帧与暂停。
func _laceration_level_two() -> void:
	_check(bool(_gs.call("grant_effect", "ks_laceration_2")), "授予裂伤II")
	var enemy: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	var first: float = _swing_until_hit(enemy)
	_check(is_equal_approx(first, _melee(enemy, -0.5)) and _ticks(enemy) == 5, "II 首刀扣0.5且不追溯流血加成，施加5跳")
	_tick(enemy, 0.55)
	var beat: float = float(enemy.get("_bleed_next_tick"))
	var second: float = _swing_until_hit(enemy)
	_check(is_equal_approx(second, _melee(enemy, 0.5)), "对流血目标近战原始攻击+0.5")
	_check(_ticks(enemy) == 5 and float(enemy.get("_bleed_next_tick")) < beat + 0.0001 and float(enemy.get("_bleed_next_tick")) > 0.0, "刷新延长结束但保留下一跳节拍")
	## 连续每0.5秒补刀，跳伤照常按秒到来
	var ticks: int = 0
	for round_index: int in range(6):
		var before: int = _ticks(enemy)
		_tick(enemy, 0.5)
		if _ticks(enemy) < before:
			ticks += 1
		enemy.call("apply_bleed", _ks, 5.0, 0.5)
	_check(ticks == 3, "持续刷新3秒内仍跳3次，不被饿死")
	## 真实物理帧：晕眩的敌人在场景里自行结算跳伤
	enemy.call("clear_bleed")
	enemy.call("apply_stun", 10.0)
	enemy.set_physics_process(true)
	enemy.call("apply_bleed", _ks, 3.0, 0.5)
	var hp: float = _hp(enemy)
	await create_timer(2.2, true, true).timeout
	enemy.set_physics_process(false)
	_check(is_equal_approx(_hp(enemy), hp - 1.0), "真实物理帧约2.2秒跳两次")
	enemy.call("clear_bleed")
	## 暂停冻结：暂停期间跳点不推进
	enemy.call("apply_bleed", _ks, 3.0, 0.5)
	enemy.set_physics_process(true)
	paused = true
	hp = _hp(enemy)
	await create_timer(1.3, true, false).timeout
	_check(is_equal_approx(_hp(enemy), hp), "暂停期间不跳伤")
	paused = false
	enemy.set_physics_process(false)
	enemy.call("clear_bleed")
	_despawn([enemy])

## 保护、归因、来源释放与派生处决。
func _protection() -> void:
	var guarded: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0), 100.0, true)
	_swing_until_hit(guarded)
	_check(bool(guarded.call("has_bleed")), "替身未保护时正常施加流血")
	guarded.set("protected_now", true)
	var hp: float = _hp(guarded)
	_tick(guarded, 3.0)
	_check(not bool(guarded.call("has_bleed")) and is_equal_approx(_hp(guarded), hp), "阶段保护期间清除流血，不扣血")
	guarded.set("protected_now", false)
	_tick(guarded, 3.0)
	_check(is_equal_approx(_hp(guarded), hp), "解除保护后不补发欠账")
	_despawn([guarded])
	## 击杀归因：流血致死归弑君者，不伪装成暴击击杀
	var victim: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0), 0.5)
	victim.call("apply_bleed", _ks, 3.0, 0.5)
	victim.call("_update_effect_states", 1.0)
	_check(bool(victim.get("is_dead")) and victim.call("kill_credit") == _ks, "流血致死走正常死亡入口，击杀归弑君者")
	_check(not bool(victim.get_meta(&"killed_by_crit", false)), "流血击杀不算暴击击杀")
	await create_timer(0.2).timeout
	## 来源释放：弱引用失效后照常结算、不崩溃
	var orphan: Node2D = _spawn_basic(_ks.global_position + Vector2(48, 48))
	var temp: Node = (load("res://scene/actors/player.gd") as Script).call("new") as Node
	orphan.call("apply_bleed", temp, 3.0, 0.5)
	temp.free()
	hp = _hp(orphan)
	orphan.call("_update_effect_states", 1.0)
	_check(is_equal_approx(_hp(orphan), hp - 0.5), "来源释放后流血照常结算、不崩溃")
	## 派生处决链不施加新流血
	var chained: Node2D = _spawn_basic(_ks.global_position + Vector2(48, 0))
	var origin: Node2D = _spawn_basic(_ks.global_position + Vector2(-48, 0), 0.5)
	origin.set("is_dead", true)
	for level: int in [1, 2, 3, 4]:
		_gs.call("grant_effect", "ks_wolf_fang_%d" % level)
	var home: Vector2 = _ks.global_position
	_ks.call("_chain_execution", origin, 2.0)
	_check(int(chained.get("damage_receipt_serial")) > 0 and not bool(chained.call("has_bleed")), "狼牙IV派生处决命中不施加流血")
	_ks.global_position = home
	_gs.set("role_effect_levels", {"kingslayer": {"ks_laceration": 2}})
	_despawn([orphan, chained, origin, victim])

## 裂伤III：即时收割、每敌2秒、多人独立、致死与重入。
func _laceration_level_three() -> void:
	_check(bool(_gs.call("grant_effect", "ks_laceration_3")), "授予裂伤III")
	var enemy: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	var harvests: int = int(_ks.get("laceration_harvests"))
	_swing_until_hit(enemy)
	_check(_ticks(enemy) == 5 and int(_ks.get("laceration_harvests")) == harvests, "首次命中只建立流血，不在同一回调里收割")
	_tick(enemy, 0.5)
	var lost: float = _swing_until_hit(enemy)
	_check(is_equal_approx(lost, _melee(enemy, 0.5) + 2.5), "0.5秒后再命中：近战(+0.5) + 收割5跳×0.5=2.5")
	_check(int(_ks.get("laceration_harvests")) == harvests + 1 and _ticks(enemy) == 5 and is_equal_approx(float(enemy.get("_bleed_next_tick")), 1.0), "收割后重新施加5秒，下一跳在1秒后")
	_check(is_equal_approx(float(enemy.get("bleed_harvest_left")), 2.0), "开始本目标2秒收割冷却")
	_tick(enemy, 1.05)
	lost = _swing_until_hit(enemy)
	_check(is_equal_approx(lost, _melee(enemy, 0.5)) and int(_ks.get("laceration_harvests")) == harvests + 1 and _ticks(enemy) == 5, "冷却内命中只刷新，不额外收割")
	## 冷却结束且只剩两跳：收割1
	_tick(enemy, 3.05)
	_check(_ticks(enemy) == 2 and float(enemy.get("bleed_harvest_left")) <= 0.0, "冷却结束、剩2跳")
	lost = _swing_until_hit(enemy)
	_check(is_equal_approx(lost, _melee(enemy, 0.5) + 1.0), "剩2跳收割1，不按剩余秒数产生碎小数")
	## 每敌独立：另一个目标在第一个冷却期间也能收割
	enemy.global_position = _ks.global_position + Vector2(400, 0)
	var other: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	other.call("apply_bleed", _ks, 5.0, 0.5)
	lost = _swing_until_hit(other)
	_check(is_equal_approx(lost, _melee(other, 0.5) + 2.5) and float(enemy.get("bleed_harvest_left")) > 0.0, "收割冷却按敌人独立计")
	## 收割致死：不给尸体挂新流血，击杀归弑君者
	other.global_position = _ks.global_position + Vector2(400, 40)
	var frail: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	frail.set("current_hp", _melee(frail, 0.5) + 1.0)
	frail.call("apply_bleed", _ks, 5.0, 0.5)
	_swing_until_hit(frail)
	_check(bool(frail.get("is_dead")) and _ticks(frail) == 0 and frail.call("kill_credit") == _ks, "收割致死不再施加流血，击杀归弑君者")
	## 普通刀先致死：不收割
	harvests = int(_ks.get("laceration_harvests"))
	var weak: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0), 0.5)
	weak.call("apply_bleed", _ks, 5.0, 0.5)
	_swing_until_hit(weak)
	_check(bool(weak.get("is_dead")) and int(_ks.get("laceration_harvests")) == harvests, "普通刀先致死则不再收割")
	## 同帧：已经结算的跳点不能再被收割
	var sync: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	sync.call("apply_bleed", _ks, 5.0, 0.5)
	sync.call("_update_effect_states", 1.0)
	_check(_ticks(sync) == 4, "先跳一下，剩4跳")
	lost = _swing_until_hit(sync)
	_check(is_equal_approx(lost, _melee(sync, 0.5) + 2.0), "收割只结算未消费的4跳，已跳部分不重算")
	## 保护目标：近战被拒绝时不收割
	sync.global_position = _ks.global_position + Vector2(400, 120)
	var guarded: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0), 100.0, true)
	guarded.call("apply_bleed", _ks, 5.0, 0.5)
	guarded.set("protected_now", true)
	harvests = int(_ks.get("laceration_harvests"))
	_ks.set("_attack_cooldown", 0.0)
	for frame: int in range(30):
		_ks.call("_physics_process", STEP)
	_check(int(_ks.get("laceration_harvests")) == harvests and int(guarded.get("damage_receipt_serial")) == 0, "无敌目标拒绝近战时不收割")
	_despawn([enemy, other, frail, weak, sync, guarded])
	await _crit_attribution()

## 回归：暴击刀未致死、随后收割致死，不能算暴击击杀（不发血盾等收益）；暴击刀本身致死仍照常。
func _crit_attribution() -> void:
	CombatRules.set_crit_disabled(false)
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_gs.call("grant_effect", "ks_blood_shield_1")
	_gs.set("crisis_level", CrisisLevel.default_level())
	var raw: float = (float(_ks.call("get_attack_damage")) + 0.5) * CombatRules.crit_damage("kingslayer")
	var harvested: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0))
	harvested.call("apply_bleed", _ks, 5.0, 0.5)
	harvested.set("current_hp", float(harvested.call("resolve_received_damage", raw)) + 0.5)
	_ks.set("next_attack_crit_bonus", 1.0)
	_ks.set("shield_cells", 0.0)
	_ks.set("temporary_blood_shield", 0.0)
	_swing_until_hit(harvested)
	await process_frame
	await process_frame
	_check(bool(harvested.get("is_dead")) and str(harvested.get("last_damage_kind")) == "bleed", "暴击刀未致死、收割致死")
	_check(not bool(harvested.get_meta(&"killed_by_crit", false)) and is_zero_approx(float(_ks.get("temporary_blood_shield"))), "收割致死不标记暴击击杀、不发血盾")
	var direct: Node2D = _spawn_basic(_ks.global_position + Vector2(16, 0), 0.5)
	direct.call("apply_bleed", _ks, 5.0, 0.5)
	_ks.set("next_attack_crit_bonus", 1.0)
	_swing_until_hit(direct)
	await process_frame
	await process_frame
	_check(bool(direct.get_meta(&"killed_by_crit", false)) and float(_ks.get("temporary_blood_shield")) > 0.0, "对照：暴击刀本身致死仍算暴击击杀并发血盾")
	CombatRules.set_crit_disabled(true)
	_despawn([harvested, direct])

## 为每个机制组重建训练场并清空本局，保留原先两进程的效果隔离。
func _setup_group(intercept: bool) -> bool:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	CombatRules.set_crit_disabled(true)
	_protected_script = GDScript.new()
	_protected_script.source_code = PROTECTED_SOURCE
	_protected_script.reload()
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		if actor.get("role_id") == "kingslayer":
			_ks = actor as Node2D
	_check(_ks != null, "训练场有弑君者")
	if _ks == null:
		return false
	_ks.set("execution_chain_hop_seconds", 0.0) ## 回归按同步结算断言，逐跳时序另有专测
	_freeze()
	if intercept:
		_ks.set("max_hp", 99)
		_ks.set("current_hp", 99.0)
		_ks.set("ai_allow_melee", false)
	return true

## 释放房间、音频并重置暴击开关；组间不退出进程。
func _cleanup_group() -> void:
	CombatRules.set_crit_disabled(false)
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	_room = null
	_ks = null
	_members.clear()

## 两组逐一执行；失败保留统一计数，组名和原行为断言保持可定位。
func _run() -> void:
	var checks_before: int = _checks
	var failures_before: int = _failures
	if await _setup_group(true):
		_intercept_data()
		await _intercept_level_one()
		await _chapter_four()
		_intercept_level_two()
		await _intercept_level_three()
		print("KS_INTERCEPT_COVERAGE: " + ", ".join(_coverage))
	await _cleanup_group()
	print("KS_INTERCEPT checks=%d failures=%d" % [_checks - checks_before, _failures - failures_before])
	checks_before = _checks
	failures_before = _failures
	if await _setup_group(false):
		_laceration_data()
		await _laceration_level_one()
		await _laceration_level_two()
		await _protection()
		await _laceration_level_three()
	await _cleanup_group()
	print("KS_LACERATION checks=%d failures=%d" % [_checks - checks_before, _failures - failures_before])
	print("KS_CHAINS checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
