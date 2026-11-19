extends SceneTree

## ===== 战术守卫：真实节点验证安全射击、爆炸近战取舍与风险来源 =====
var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _w: Node2D = null
var _k: Node2D = null
var _wa: Node = null
var _ka: Node = null
const SPIN_SECONDS: float = 5.0 ## 弑君者扳机过载刀圈时长（squad_actor.apply_pickup）。
const THRUST_SECONDS: float = 6.0 ## 弑君者穿甲突刺时长（squad_actor.apply_pickup）。

## 自动加载完成后再编译队伍脚本。
func _initialize() -> void:
	## 本套断言精确伤害（刀圈节拍等）：先关掉暴击掷骰，避免 5% 暴击造成随机波动
	CombatRules.set_crit_disabled(true)
	call_deferred("_run")

## 真实断言逐项计数，退出码不替代测试结论。
func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("SQUAD_TACTICS_FAIL: " + message)

## 实例化真实敌人，冻结战斗只隔离决策输入，不替换攻击实现。
func _enemy(point: Vector2, bomber: bool = false) -> Node2D:
	var path: String = "res://resources/enemies/common/enemy_bomber.tscn" if bomber else "res://resources/enemies/common/enemy_basic.tscn"
	var enemy: Node2D = load(path).instantiate() as Node2D
	enemy.set("config", enemy.get("config").duplicate())
	enemy.position = point
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	return enemy

## 检查实际射击安全与孤立近战资源取舍。
func _run() -> void:
	_room = load("res://scene/squad_test.tscn").instantiate()
	root.add_child(_room)
	current_scene = _room
	await physics_frame
	_w = _room.get("members")[0] as Node2D
	_k = _room.get("members")[1] as Node2D
	_wa = _room.get("_ais")[0]
	_ka = _room.get("_ais")[1]
	for member: Node in _room.get("members"):
		member.set_physics_process(false)
		member.set("is_controlled", false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	_room.set_physics_process(false)
	_room.set_process(false)
	_wa.call("_ensure_target")
	_wa.get("_support").call("_prepare", 0.0)
	_ka.call("_prepare", 0.0)
	var bomber: Node2D = _enemy(Vector2(128, 104), true)
	bomber.get("config").set("explode_damage", 2.0) ## 固定2伤夹具，不依赖已削弱的正式自爆虫。
	bomber.set("current_hp", 1)
	_w.position = Vector2(72, 104)
	_k.position = Vector2(128, 120)
	_check(not bool(_wa.call("_safe_finishing_shot", bomber, _k)), "W不引爆伙伴脚边致死自爆虫")
	_k.set("is_invincible", true)
	_k.set("invincible_time_left", 0.8)
	_check(bool(_wa.call("_safe_finishing_shot", bomber, _k)), "已有真实保护窗口允许远程清虫")
	_k.set("is_invincible", false)
	_k.set("invincible_time_left", 0.0)
	_k.position = Vector2(192, 104)
	_w.position = Vector2(128, 116)
	_check(not bool(_wa.call("_safe_finishing_shot", bomber, _k)), "W自身在爆圈中也先撤离再射")
	_w.position = Vector2(72, 104)
	_k.position = Vector2(128, 120)
	_check(not bool(_ka.call("_melee_safe_to_commit")), "有远程队友时禁止无保护致死近战")
	_w.set("is_downed", true)
	_k.set("current_hp", 4)
	_check(bool(_ka.call("_can_finish_explosive", bomber)), "孤立且4HP可承担真实2伤后清敌")
	_k.set("current_hp", 2)
	_check(not bool(_ka.call("_can_finish_explosive", bomber)), "残血不会盲目同归于尽")
	_k.set("shield_cells", 1)
	_check(bool(_ka.call("_can_finish_explosive", bomber)), "真实护盾可用于爆炸取舍")
	_k.set("shield_cells", 0)
	_k.set("current_hp", 4)
	bomber.set("damage_multiplier", 2.0)
	_check(not bool(_ka.call("_can_finish_explosive", bomber)), "预计爆伤使用精英真实伤害倍率")
	bomber.queue_free()
	await process_frame
	await physics_frame
	_w.position = Vector2(96, 104)
	_k.position = Vector2(128, 104)
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.0)
	var guard: Node2D = _enemy(Vector2(104, 104))
	_check(not bool(_ka.call("_can_rescue", _w)), "尸体被敌人守住时不能直接停火读条")
	guard.queue_free()
	await process_frame
	await physics_frame
	_check(bool(_ka.call("_can_rescue", _w)), "危险清除后允许实际救援")
	_w.set("is_downed", false)
	var source: Node2D = _enemy(Vector2(192, 104))
	var hazard: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
	hazard.set("source", source)
	hazard.set("duration", 2.0)
	hazard.set("blast_radius", 24.0)
	hazard.position = _k.position
	_room.add_child(hazard)
	hazard.set_physics_process(false)
	hazard.set("_remaining", 0.2)
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) >= 5.0, "真实伤害预警进入预测风险")
	hazard.set("damage", 0)
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) < 1.0, "零伤害视觉提示不构成爆炸风险")
	hazard.set("damage", 2)
	source.set("is_dead", true)
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) < 1.0, "死亡施法者预警不构成风险")
	hazard.queue_free()
	source.queue_free()
	await process_frame
	var bomb: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	bomb.position = _k.position
	_room.add_child(bomb)
	bomb.set_process(false)
	bomb.set("_timer", 0.2)
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) >= 6.0, "庞贝真实追踪爆炸也参与风险")
	_check(float(_ka.call("_position_risk", _k.position + Vector2(48, 0), 0.4)) < 1.0, "离开真实爆圈后风险降低")
	bomb.queue_free()
	await process_frame
	_ka.set("cover_seek_count", 3)
	_ka.set("cover_reached_count", 2)
	_ka.call("reset_brain")
	_check(int(_ka.get("cover_seek_count")) == 0 and int(_ka.get("cover_reached_count")) == 0, "重试清除真实掩体统计")
	_wa.set("cover_seek_count", 3)
	_wa.set("cover_reached_count", 2)
	_wa.call("reset_brain")
	_check(int(_wa.get("cover_seek_count")) == 0 and int(_wa.get("cover_reached_count")) == 0, "W组合公共层同步重试归零")
	_test_turn_limit_and_items()
	await _test_special_weapons()
	await _test_attack_directions()
	await _test_low_pressure_pursuit()
	await _test_spiral_rotation()
	await _test_empowered_offense()
	await _test_reflecting_boss()
	await _test_reflected_bullet_risk()
	await _test_support_pickup_preview()
	_room.queue_free()
	await process_frame
	print("SQUAD_TACTICS_%s: checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await create_timer(0.4, true, false, true).timeout
	await process_frame
	quit(0 if _failures == 0 else 1)
## 真实角色验证连续转向、重试、4心再生及八种道具的实际属性差异。
func _test_turn_limit_and_items() -> void:
	_k.call("reset_member")
	_k.set_physics_process(false)
	_k.position = Vector2(112, 104)
	_ka.call("reset_brain")
	var previous: Vector2 = Vector2.ZERO
	var changes: int = 0
	for frame: int in range(8):
		_ka.call("_prepare", 1.0 / 60.0)
		var desired: Vector2 = [Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2.DOWN][frame % 4]
		var actual: Vector2 = _ka.call("_stabilize_move", desired)
		if actual != Vector2.ZERO:
			if previous != Vector2.ZERO and actual.normalized().dot(previous.normalized()) < 0.99:
				changes += 1
			previous = actual
	_check(changes <= 3, "0.15秒交替走位最多三次转向")
	_ka.call("reset_brain")
	_check((_ka.get("_steer_changes") as Array).is_empty(), "重试清理转向窗口")
	var medkit: PickupConfig = load("res://resources/pickups/pickup_medkit.tres") as PickupConfig
	_k.set("current_hp", 3)
	_k.call("apply_pickup", medkit)
	_k.call("_update_pickup_effects", medkit.duration - 0.1)
	_check(int(_k.get("current_hp")) == 3, "医疗仍按配置延迟%.1f秒结算" % medkit.duration)
	_k.call("_update_pickup_effects", 0.2)
	_check(int(_k.get("current_hp")) == 4, "弑君者真实上限回到4心")
	_k.call("apply_pickup", medkit)
	_k.call("_update_pickup_effects", medkit.duration + 0.1)
	_check(int(_k.get("current_hp")) == 4, "满血医疗不降低弑君者生命")
	var speed: PickupConfig = load("res://resources/pickups/pickup_speed.tres") as PickupConfig
	_k.call("apply_pickup", speed)
	_check(is_equal_approx(float(_k.get("currrunt_move_speed_multiplier")), float(_k.get("base_move_speed_multiplier")) * speed.move_speed_multiplier), "疾行替换限时移速倍率为%.2f" % speed.move_speed_multiplier)
	_k.call("apply_pickup", load("res://resources/pickups/pickup_shield.tres"))
	_check(int(_k.get("shield_cells")) == 1, "弑君者获得实际护盾")
	_k.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_check(is_equal_approx(float(_k.get("sprint_time_left")), 6.0), "状态强化进入六秒冲刺而非射击形态")
	_check(int(_k.get("attack_override")) == 1 and is_equal_approx(float(_k.get("attack_override_left")), 6.0) and is_equal_approx(float(_k.call("get_attack_radius")), 51.2), "状态强化同时带六秒刀圈并沿用冲刺刀距")
	var interval: float = float(_k.get("melee_interval"))
	_check(not bool(_k.call("apply_pickup", load("res://resources/pickups/pickup_rapid.tres"))) and is_equal_approx(float(_k.get("attack_override_left")), 6.0), "状态强化期间扳机过载不叠加")
	_check(not bool(_k.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))) and int(_k.get("attack_override")) == 1, "状态强化期间穿甲弹不叠加")
	_k.set("sprint_time_left", 0.0)
	_k.call("apply_pickup", load("res://resources/pickups/pickup_rapid.tres"))
	_check(is_equal_approx(float(_k.get("melee_interval")), interval) and int(_k.get("attack_override")) == 1 and is_equal_approx(float(_k.get("attack_override_left")), SPIN_SECONDS), "扳机过载替换%.0f秒持续刀圈" % SPIN_SECONDS)
	_k.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	_check(int(_k.get("attack_override")) == 2 and is_equal_approx(float(_k.call("get_attack_radius")), 72.0) and is_equal_approx(float(_k.get("attack_override_left")), THRUST_SECONDS), "穿甲替换%.0f秒窄长刺击" % THRUST_SECONDS)
	var victim: Node2D = _enemy(Vector2(120, 104))
	victim.set("current_hp", 10)
	var shockwave: PickupConfig = load("res://resources/pickups/pickup_shockwave.tres") as PickupConfig
	_k.call("apply_pickup", shockwave)
	_check(int(victim.get("current_hp")) == 10 - int(shockwave.shockwave_damage), "震荡拾取实际造成%d伤害" % int(shockwave.shockwave_damage))
	_k.call("apply_pickup", load("res://resources/pickups/pickup_slowfield.tres"))
	_check(not _room.find_children("*", "SlowField", true, false).is_empty(), "弑君者拾取实际生成减速区域")

## 真敌验证360伤害节拍、窄长箭头的前后侧边界、计时互斥和W效果独立。
func _test_special_weapons() -> void:
	for enemy: Node in get_nodes_in_group("enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_k.call("reset_member")
	_k.set_physics_process(false)
	_k.set("is_controlled", true)
	_k.position = Vector2(112, 104)
	var enemies: Array[Node2D] = []
	for offset: Vector2 in [Vector2(30, 0), Vector2(-30, 0), Vector2(0, 30), Vector2(0, -30)]:
		var enemy: Node2D = _enemy(_k.position + offset)
		enemy.set("current_hp", 10)
		enemies.append(enemy)
	_k.call("apply_pickup", load("res://resources/pickups/pickup_rapid.tres"))
	_k.call("_update_melee", 0.01)
	_check(enemies.all(func(enemy: Node2D) -> bool: return int(enemy.get("current_hp")) == 8), "刀圈首轮实际命中前后左右四敌")
	_k.call("_update_melee", 0.05)
	_check(enemies.all(func(enemy: Node2D) -> bool: return int(enemy.get("current_hp")) == 8), "持续刀圈不逐帧重复扣血")
	var spin_interval: float = float(_k.call("get_attack_interval"))
	_k.call("_update_melee", spin_interval - 0.05)
	_check(enemies.all(func(enemy: Node2D) -> bool: return int(enemy.get("current_hp")) == 6), "刀圈按普攻间隔/1.35（%.2f秒）节拍持续伤害" % spin_interval)
	var spin_left: float = float(_k.get("attack_override_left"))
	_k.call("_update_pickup_effects", spin_left - 0.1)
	_check(int(_k.get("attack_override")) == 1, "刀圈时长结束前仍保持刀圈")
	_k.call("_update_pickup_effects", 0.11)
	_check(int(_k.get("attack_override")) == 0, "刀圈时长结束后恢复普通攻击")
	for enemy: Node2D in enemies:
		enemy.queue_free()
	await process_frame
	await physics_frame
	enemies.clear()
	for offset: Vector2 in [Vector2(60, 0), Vector2(20, 20), Vector2(-20, 0), Vector2(80, 0)]:
		var enemy: Node2D = _enemy(_k.position + offset)
		enemy.set("current_hp", 10)
		enemies.append(enemy)
	var origin: Vector2 = _k.position
	var move_multiplier: float = float(_k.get("currrunt_move_speed_multiplier"))
	_k.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.call("_resolve_slash")
	_check(int(enemies[0].get("current_hp")) == 7, "刺击命中普通刀距以外的前方敌人且伤害加1")
	_check(int(enemies[1].get("current_hp")) == 10 and int(enemies[2].get("current_hp")) == 10 and int(enemies[3].get("current_hp")) == 10, "刺击避开侧面、身后及72px以外目标")
	_check(_k.position == origin and is_equal_approx(float(_k.get("currrunt_move_speed_multiplier")), move_multiplier), "刺击不提供位移或移速加成")
	_k.set("_attack_elapsed", 0.0)
	_k.set("_attack_hit", false)
	_k.call("_update_melee", 0.10)
	_check(int(enemies[0].get("current_hp")) == 7, "突刺刀锋未接近60px目标前不提前结算伤害")
	_k.call("_update_melee", 0.081)
	_check(int(enemies[0].get("current_hp")) == 4, "突刺刀尖到达前方时结算一次3点伤害")
	_k.call("activate_sprint", 6.0)
	_check(int(_k.get("attack_override")) == 1 and int(_k.call("get_attack_damage")) == 3, "状态强化把突刺换成刀圈，伤害为强化3点")
	_k.call("_update_pickup_effects", 6.01)
	_check(int(_k.get("attack_override")) == 0, "状态强化刀圈与冲刺同时到期")
	_k.set("sprint_time_left", 0.0)
	_k.call("apply_pickup", load("res://resources/pickups/pickup_rapid.tres"))
	_check(int(_k.get("attack_override")) == 1 and is_equal_approx(float(_k.get("attack_override_left")), SPIN_SECONDS), "后拾取刀圈替换刺击并重置%.0f秒" % SPIN_SECONDS)
	_check(int(_k.call("get_attack_damage")) == 2, "切换刀圈不保留突刺加1")
	_k.call("reset_member")
	_check(int(_k.get("attack_override")) == 0 and float(_k.get("attack_override_left")) == 0.0, "重试清理特化攻击")
	_w.call("reset_member")
	var rapid: PickupConfig = load("res://resources/pickups/pickup_rapid.tres") as PickupConfig
	_w.call("apply_pickup", rapid)
	_check(is_equal_approx(float(_w.get("rapid_buff_time_left")), rapid.duration) and int(_w.get("attack_override")) == 0, "W扳机仍是按配置%.1f秒速射" % rapid.duration)
	_w.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	_check(int(_w.get("bullet_pierce")) == 3 and float(_w.get("pierce_buff_time_left")) == 10.0, "W穿甲仍是原十秒穿透")

## 非45度输入验证真实弹丸与主控方向键挥砍/突刺均吸附八向，且主控不再近敌自动挥砍。
func _test_attack_directions() -> void:
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	_w.set_physics_process(false)
	_k.set_physics_process(false)
	_w.position = Vector2(112, 104)
	_k.position = Vector2(112, 104)
	_k.set("is_controlled", true)
	_check((_w.call("snap_attack_direction", Vector2.ZERO) as Vector2) == Vector2.ZERO, "零输入不凭空开火")
	for index: int in range(8):
		var angle: float = float(index) * PI / 4.0
		var desired: Vector2 = Vector2.from_angle(angle + deg_to_rad(17.0))
		var expected: Vector2 = Vector2(roundf(cos(angle)), roundf(sin(angle))).normalized()
		var previous: Array[Node] = _room.get_children()
		_w.call("_spawn_bullet", desired)
		var found: bool = false
		for child: Node in _room.get_children():
			if not previous.has(child) and child.has_method("launch_from"):
				found = (child.get("direction") as Vector2).is_equal_approx(expected)
				child.queue_free()
		_check(found, "真实射击吸附八向：" + str(index))
		var target: Node2D = _enemy(_k.position + desired * 20.0)
		for mode: int in range(2):
			_k.call("reset_member")
			_k.set_physics_process(false)
			_k.set("is_controlled", true)
			_k.position = Vector2(112, 104)
			if mode == 1:
				_k.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
			_k.call("_update_melee", 0.0)
			_check(float(_k.get("_attack_elapsed")) < 0.0, "主控不再近敌自动挥砍：%d/%d" % [index, mode])
			_k.set("manual_attack_input", desired)
			_k.call("_update_melee", 0.0)
			_check((_k.get("_attack_dir") as Vector2).is_equal_approx(expected) and float(_k.get("_attack_elapsed")) >= 0.0, "主控方向键挥砍/突刺吸附八向：%d/%d" % [index, mode])
		target.queue_free()
		await process_frame
		await physics_frame

## 星熊反伤期间队友不选她、不朝她起刀，刀光扫到时收刀；反伤结束恢复。
func _test_reflecting_boss() -> void:
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	_w.set_physics_process(false)
	_k.set_physics_process(false)
	_w.set("is_controlled", false)
	_k.set("is_controlled", false)
	_wa.call("reset_brain")
	_ka.call("reset_brain")
	_wa.call("_ensure_target")
	var support: Node = _wa.get("_support")
	support.set("target_body", _w)
	support.call("_prepare", 0.1)
	_ka.call("_prepare", 0.1)
	var hoshi: Node2D = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate() as Node2D
	hoshi.position = Vector2(140, 104)
	_room.add_child(hoshi)
	hoshi.set_physics_process(false)
	hoshi.set("active", true)
	hoshi.set("arrival_active", false)
	_k.position = Vector2(140.0 - float(_k.call("get_attack_radius")) - 2.0, 104.0)
	_w.position = Vector2(60, 104)
	await physics_frame
	_check(not bool(hoshi.call("reflects_attacks")), "未开荆棘的星熊不算反伤")
	hoshi.set("thorns_left", 6.0)
	_check(bool(hoshi.call("reflects_attacks")), "星熊荆棘期间标记反伤")
	_check(_wa.call("_best_tactical_enemy", _k, false) == null, "W不把反伤星熊当作走位目标")
	_wa.set("_fire_target", hoshi)
	_wa.set("_fire_lock_left", 1.0)
	_check(_wa.call("_choose_fire_target", _k, null) == null, "W开反伤后立即放弃已锁定的星熊")
	_ka.set("_combat_target", hoshi)
	_ka.set("_lock_left", 1.0)
	_ka.call("_choose_combat_target")
	_check(_ka.get("_combat_target") == null, "弑君者开反伤后立即放弃已锁定的星熊")
	_k.set("_attack_cooldown", 0.0)
	_k.set("_attack_elapsed", -1.0)
	_k.set("ai_allow_melee", true)
	_k.call("_update_melee", 0.016)
	_check(float(_k.get("_attack_elapsed")) < 0.0, "弑君者不朝刀距内的反伤星熊自动起刀")
	_k.set("_attack_dir", Vector2.RIGHT)
	_check(bool(_ka.call("_melee_safe_to_commit")), "未起刀时旧方向不阻止砍其他敌人")
	_k.set("_attack_elapsed", 0.0)
	_check(not bool(_ka.call("_melee_safe_to_commit")), "已起手的刀光会扫到反伤星熊时收刀")
	_k.set("_attack_dir", Vector2.LEFT)
	_check(bool(_ka.call("_melee_safe_to_commit")), "背向反伤星熊的刀不受影响")
	_k.set("_attack_elapsed", -1.0)
	var normal_override: Variant = _k.get("attack_override")
	_k.set("attack_override", ((_k.get_script() as GDScript).get_script_constant_map()["AttackOverride"] as Dictionary)["SPIN"])
	_check(not bool(_ka.call("_melee_safe_to_commit")), "刀圈覆盖反伤星熊时暂停结算")
	_k.set("attack_override", normal_override)
	hoshi.set("thorns_left", 0.0)
	_check(_wa.call("_best_tactical_enemy", _k, false) == hoshi, "反伤结束W恢复攻击星熊")
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.1)
	_ka.call("_choose_combat_target")
	_check(_ka.get("_combat_target") == hoshi, "反伤结束弑君者恢复攻击星熊")
	_k.set("_attack_cooldown", 0.0)
	_k.set("ai_allow_melee", true)
	_k.call("_update_melee", 0.016)
	_check(float(_k.get("_attack_elapsed")) >= 0.0, "反伤结束弑君者恢复自动起刀")
	hoshi.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")

## 低压力余敌换位与危险时禁追，使用实际角色/地图和敌人。
func _test_low_pressure_pursuit() -> void:
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	_w.set_physics_process(false)
	_k.set_physics_process(false)
	_w.set("is_controlled", false)
	_k.set("is_controlled", false)
	_w.position = Vector2(80, 104)
	_k.position = Vector2(112, 104)
	_wa.call("_ensure_target")
	var support: Node = _wa.get("_support")
	support.set("target_body", _w)
	support.call("_prepare", 0.1)
	var target: Node2D = _enemy(Vector2(140, 120))
	_check(not bool(_wa.call("_shot_lines_up", target)), "八向射击不把偏轴余敌当成能命中")
	_check(bool(support.call("_has_low_combat_pressure")), "单个远敌且无迫近弹幕判为低压力")
	var move: Vector2 = support.call("_pursue_enemy_move", target, 40.0)
	_check(move.length() > 0.1, "低压力偏轴余敌主动寻找可达攻击站位")
	var first_goal: Vector2 = support.get("_pursuit_goal") as Vector2
	for index: int in range(17):
		support.call("_prepare", 0.1)
		support.call("_pursue_enemy_move", target, 40.0)
	_check(int(support.get("_blocked_enemy_id")) == target.get_instance_id() and float(support.get("_blocked_left")) > 0.0, "追敌1.5秒未进展标记停滞并重算路线")
	_check((support.get("_pursuit_goal") as Vector2).distance_to(first_goal) > 1.0, "停滞后尝试不同攻击站位")
	var alternative: Node2D = _enemy(Vector2(200, 104))
	_check(float(support.call("_enemy_priority", alternative)) < float(support.call("_enemy_priority", target)), "短时降低卡住目标优先级以清理其他余敌")
	alternative.queue_free()
	await process_frame
	await physics_frame
	target.position = Vector2(140, 104)
	## 首个受击者预演读的是物理服务器里的真实碰撞体位置：移动敌人后必须等一帧再判，否则读到旧位置。
	await physics_frame
	_check(bool(_wa.call("_shot_lines_up", target)), "对齐八向射线允许有效开火")
	target.position = Vector2(148, 104)
	_w.position = Vector2(-200, -200)
	_ka.call("reset_brain")
	_ka.call("_physics_process", 0.1)
	_check((_k.get("ai_move_input") as Vector2).x > 0.0, "低压力时弑君者不因远离队友而放弃前方余敌")
	_w.position = Vector2(80, 104)
	support.call("reset_brain")
	support.call("_prepare", 0.1)
	target.position = Vector2(140, 104)
	var extras: Array[Node2D] = []
	for point: Vector2 in [Vector2(140, 120), Vector2(140, 88), Vector2(140, 72), Vector2(280, 104), Vector2(300, 104)]:
		extras.append(_enemy(point))
	await physics_frame
	_check(bool(support.call("_has_low_combat_pressure")), "剩余六敌即使四名在视野内仍进入清场追敌")
	var seventh: Node2D = _enemy(Vector2(320, 104))
	await physics_frame
	_check(not bool(support.call("_has_low_combat_pressure")), "剩余七敌仍按局部密度判断压力")
	for enemy: Node2D in extras:
		enemy.queue_free()
	seventh.queue_free()
	await process_frame
	await physics_frame
	var hazard: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
	hazard.set("source", target)
	hazard.set("blast_radius", 30.0)
	hazard.set("duration", 0.2)
	hazard.set("damage", 2)
	hazard.position = _k.position
	_room.add_child(hazard)
	hazard.set_process(false)
	hazard.set("_remaining", 0.1)
	await physics_frame
	_ka.call("_prepare", 0.1)
	_check(not bool(_ka.call("_has_low_combat_pressure")), "迫近真实爆炸立即退出主动追敌")
	hazard.queue_free()
	target.queue_free()
	await process_frame

## 强化螺旋每次真实四向旋转15度，冷却内不重复发射。
func _test_spiral_rotation() -> void:
	_w.call("reset_member")
	_w.set_physics_process(false)
	_w.position = Vector2(112, 104)
	_w.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	var timer: Timer = _w.get("shooting_timer") as Timer
	timer.stop()
	_w.call("_try_auto_spiral_shoot")
	var phase: float = float(_w.get("spiral_phase"))
	var previous: Array[Node] = _room.get_children()
	_w.call("_try_auto_spiral_shoot")
	_check(_room.get_children().size() == previous.size() and is_equal_approx(float(_w.get("spiral_phase")), phase), "螺旋冷却内不额外生成弹丸或推进相位")
	timer.stop()
	_w.call("_try_auto_spiral_shoot")
	var directions: Array[Vector2] = []
	for child: Node in _room.get_children():
		if not previous.has(child) and child.has_method("launch_from"):
			directions.append(child.get("direction") as Vector2)
			child.queue_free()
	_check(directions.size() == 4, "螺旋实际四向发射")
	var rotated: bool = directions.size() == 4
	for index: int in range(directions.size()):
		rotated = rotated and directions[index].is_equal_approx(Vector2.from_angle(PI / 12.0 + float(index) * PI / 2.0))
	_check(rotated, "螺旋四向每拍保留15度连续旋转而非八向吸附")
	_w.call("reset_member")

## 真实强化拾取、生命与迫近伤害门控，以及内侧输出站位和普通方向保持。
func _test_empowered_offense() -> void:
	for enemy: Node in get_nodes_in_group("enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	for member: Node in [_w, _k]:
		member.set_physics_process(false)
		member.set("is_controlled", false)
	_w.position = Vector2(80, 104)
	_k.position = Vector2(112, 104)
	_wa.call("reset_brain")
	_ka.call("reset_brain")
	_wa.call("_ensure_target")
	var support: Node = _wa.get("_support") as Node
	support.call("_prepare", 0.0)
	_ka.call("_prepare", 0.0)
	_w.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_k.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_check(bool(support.call("_has_empowered_offense")) and bool(_ka.call("_has_empowered_offense")), "真实状态强化且健康时两种AI进入主动输出")
	for member: Node in [_w, _k]:
		member.set("current_hp", 1)
		member.set("shield_cells", 0)
	_check(not bool(support.call("_has_empowered_offense")) and not bool(_ka.call("_has_empowered_offense")), "强化裸1心禁止激进")
	for member: Node in [_w, _k]:
		member.set("shield_cells", 1)
	_check(bool(support.call("_has_empowered_offense")) and bool(_ka.call("_has_empowered_offense")), "强化1心有实际承伤盾可输出")
	for member: Node in [_w, _k]:
		member.set("current_hp", 2)
		member.set("shield_cells", 0)
	var target: Node2D = _enemy(Vector2(150, 104))
	_k.position = Vector2(48, 104)
	_w.set("form_buff_time_left", 0.0)
	_wa.call("_physics_process", 1.0 / 60.0)
	var normal_w: Vector2 = _w.get("ai_move_input") as Vector2
	_w.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_wa.call("_physics_process", 1.0 / 60.0)
	var boosted_w: Vector2 = _w.get("ai_move_input") as Vector2
	_check(normal_w.x < -0.1 and boosted_w.length() < 0.01, "W强化减少无威胁退距并维持实际输出 normal=%s boost=%s" % [normal_w, boosted_w])
	_w.position = Vector2(48, 104)
	_k.position = Vector2(112, 104)
	var radius: float = float(_k.call("get_attack_radius"))
	target.position = _k.position + Vector2(radius - 5.0, 0.0)
	_ka.set("_combat_target", target)
	_k.set("current_hp", 1)
	var cautious_k: Vector2 = _ka.call("_combat_move")
	_k.set("current_hp", 2)
	var boosted_k: Vector2 = _ka.call("_combat_move")
	_check(cautious_k.length() < 0.01 and boosted_k.x > 0.0, "健康冲刺形态实际进入更内侧刀圈，裸1心保持边缘")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector2(130, 104)
	var shape_node: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(6, 20)
	shape_node.shape = shape
	wall.add_child(shape_node)
	_room.add_child(wall)
	target.position = Vector2(144, 104)
	_w.position = _k.position
	await physics_frame
	_check(not bool(_ka.call("_segment_clear", _k.position, target.position)), "真实World墙阻挡身体直走")
	_check((_ka.call("_combat_move") as Vector2).length() < 0.01, "已在刀距内隔墙可输出，不再要求刀光World射线而绕路")
	_check(not bool(_wa.call("_shot_lines_up", target)), "W仍禁止隔真实墙射击")
	wall.queue_free()
	await process_frame
	await physics_frame
	_w.position = Vector2(48, 104)
	target.position = _k.position + Vector2(radius - 5.0, 0.0)
	var hazard: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
	hazard.set("source", target)
	hazard.set("blast_radius", 80.0)
	hazard.position = _k.position
	_room.add_child(hazard)
	hazard.set_physics_process(false)
	hazard.set("_remaining", 0.1)
	await physics_frame
	_check(not bool(support.call("_has_empowered_offense")) and not bool(_ka.call("_has_empowered_offense")), "真实即将爆炸预警立即取消两人强化进攻")
	hazard.queue_free()
	target.queue_free()
	await process_frame
	await physics_frame
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.0)
	_ka.call("_stabilize_move", Vector2.RIGHT)
	_ka.call("_prepare", 0.05)
	var held: Vector2 = _ka.call("_stabilize_move", Vector2.LEFT)
	_check(held.x > 0.0, "弑君者安全方向保持0.18秒，短窗反向不左右摇摆")
	## 掉头另有0.25秒反向防抖（squad_ai_base.REVERSAL_HOLD），探测时刻须落在其后。
	_ka.call("_prepare", 0.21)
	var released: Vector2 = _ka.call("_stabilize_move", Vector2.LEFT)
	_check(released.x < 0.0, "方向保持到期能响应新路径，不永久锁方向")
	_w.call("reset_member")
	_k.call("reset_member")

## C01：同一颗真实远程弹翻成友方后退出共享风险，回弹成敌对后下一帧恢复。
func _test_reflected_bullet_risk() -> void:
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	_w.set_physics_process(false)
	_k.set_physics_process(false)
	_w.set("is_controlled", false)
	_k.set("is_controlled", false)
	_w.position = Vector2(72, 104)
	_k.position = Vector2(128, 104)
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.1)
	## 注意：--script 测试在 autoload 就绪前编译，不能用 RangedBullet 这类 class_name 标注（其脚本依赖 GameState）。
	var bullet: Node2D = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.position = _k.position + Vector2(-10, 0)
	_room.add_child(bullet)
	bullet.set_physics_process(false)
	await physics_frame
	await physics_frame
	var hostile_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check(hostile_risk > 0.0, "敌对远程弹停在身前仍进入避险风险（实际 %.2f）" % hostile_risk)
	bullet.call("reflect_back", _k, 1.0, false)
	await physics_frame
	await physics_frame
	_check(not bool(bullet.call("is_hostile_flight")), "反射后被判为友方飞行")
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) < 0.01, "反射后的友方弹不再触发避险")
	bullet.call("return_to_player", _k.position + Vector2(0, 14))
	await physics_frame
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) > 0.0, "回弹成敌对后恢复危险感知")
	bullet.queue_free()
	await process_frame
	await physics_frame

## C02：支援治疗/护盾候选复用执行层预演，支援半径外的队友不再被追逐。
func _test_support_pickup_preview() -> void:
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await process_frame
	await physics_frame
	_w.call("reset_member")
	_k.call("reset_member")
	_w.set_physics_process(false)
	_k.set_physics_process(false)
	_w.set("is_controlled", false)
	_k.set("is_controlled", false)
	_k.position = Vector2(256, 104)
	_w.position = Vector2(60, 104)
	_w.set("current_hp", 1)
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.1)
	var heal_config: PickupConfig = load("res://resources/pickups/pickup_ally_heal.tres") as PickupConfig
	_check(not bool(_ka.call("_pickup_is_useful", heal_config)), "支援半径%.0fpx外的缺血队友不构成医疗支援候选（实际距离196）" % heal_config.support_radius)
	var item: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	item.set("config", heal_config)
	item.position = _k.position + Vector2(0, 10)
	_room.add_child(item)
	_check(not (_ka.call("_scan_pickups") as Array).has(item), "候选列表不含射程外的支援医疗")
	_w.position = _k.position + Vector2(-120, 0)
	_check(bool(_ka.call("_pickup_is_useful", heal_config)), "支援半径内的缺血队友恢复候选")
	_check((_ka.call("_scan_pickups") as Array).has(item), "候选列表重新包含可用的支援医疗")
	## 孤注免疗由执行层预演一并覆盖，公共层不再自己判断。
	_w.set("last_stand_left", 2.0)
	_check(not bool(_ka.call("_pickup_is_useful", heal_config)), "孤注免疗的队友不再算医疗支援候选")
	_w.set("last_stand_left", 0.0)
	item.queue_free()
	await process_frame
	await physics_frame
