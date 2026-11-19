extends SceneTree

## =============================================================================
## test_squad_builds.gd - 队友AI构筑专项回归：极端组合/完整构筑下的决策与老问题守卫
## =============================================================================
## 两部分：
##   ① 定点断言：孤注拒收补给、捡不起来的道具放弃、惊喜IV/扩容放盒、高移速防过冲、
##      翻滚距离与穿敌翻滚、防反窗口不交闪避——均为真实角色/真实敌人/真实道具节点。
##   ② 实战回放：用 squad_build_trainer.gd 在真实地图上跑极端构筑，
##      对抽搐/卡墙/缓速/原地徘徊/道具悬停设硬阈值（老问题不许回来）。
## 运行：godot --headless --path <project> --script res://_tools/tests/squad/test_squad_builds.gd
## =============================================================================
var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _w: Node2D = null
var _k: Node2D = null
var _wa: Node = null
var _ka: Node = null

## 自动加载完成后再编译队伍脚本。
func _initialize() -> void:
	CombatRules.set_crit_disabled(true)
	call_deferred("_run")

## 逐项计数，失败打印原因。
func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("SQUAD_BUILDS_FAIL: " + message)

## 冻结的真实敌人：只隔离决策输入，不替换判定实现。
func _enemy(point: Vector2, key: String = "enemy_basic") -> Node2D:
	var paths: Script = load("res://scene/combat/enemy_paths.gd") as Script
	var enemy: Node2D = (load(str(paths.call("scene_path", key))) as PackedScene).instantiate() as Node2D
	var config: Resource = (enemy.get("config") as Resource).duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	enemy.position = point
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	return enemy

## 清掉场上敌人/道具/盒子，等一帧让释放生效。
func _clear_field() -> void:
	for group: StringName in [&"enemy", &"pickup", &"w_time_bomb", &"enemy_bullet"]:
		for node: Node in get_nodes_in_group(group):
			node.queue_free()
	await process_frame
	await physics_frame

## 写入一组效果等级（跳过合法升级校验，专测极限构筑）。
func _build(levels: Dictionary) -> void:
	var state: Node = root.get_node("GameState")
	var copy: Dictionary = {}
	for role: String in levels.keys():
		copy[role] = (levels[role] as Dictionary).duplicate(true)
	state.set("role_effect_levels", copy)

func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_room = (load("res://scene/squad_test.tscn") as PackedScene).instantiate()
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
	_wa.call("_ensure_target")
	_wa.get("_support").call("_prepare", 0.0)
	_ka.call("_prepare", 0.0)
	await _test_last_stand()
	await _test_pickup_contact_guard()
	await _test_w_box_policy()
	await _test_trio_blast()
	await _test_fast_arrival()
	await _test_dodge_builds()
	await _test_deflect_window()
	_build({})
	_room.queue_free()
	_room = null
	await process_frame
	await physics_frame
	await _test_training_episodes()
	print("SQUAD_BUILDS_%s: checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await create_timer(0.4, true, false, true).timeout
	await process_frame
	quit(0 if _failures == 0 else 1)

## 孤注II零血行动：拒收治疗/护盾的道具不再当目标，全力进攻并允许清掉致死自爆虫。
func _test_last_stand() -> void:
	await _clear_field()
	_build({"kingslayer": {"ks_last_stand": 2}})
	_k.call("reset_member")
	_k.position = Vector2(112, 104)
	_ka.call("reset_brain")
	_ka.call("_prepare", 1.0 / 60.0)
	var medkit: PickupConfig = load("res://resources/pickups/pickup_medkit.tres") as PickupConfig
	var shield: PickupConfig = load("res://resources/pickups/pickup_shield.tres") as PickupConfig
	_k.set("current_hp", 2.0)
	_check(bool(_ka.call("_pickup_is_useful", medkit)), "常态缺血时医疗包仍是有用补给")
	_k.set("current_hp", 0.0)
	_k.set("last_stand_left", 3.0)
	_check(bool(_k.call("is_last_stand_active")), "夹具进入孤注零血行动")
	_check(not bool(_ka.call("_pickup_is_useful", medkit)) and not bool(_ka.call("_pickup_is_useful", shield)), "孤注期间不去捡会被拒收的医疗/护盾")
	_check(not bool(_k.call("apply_pickup", medkit)), "真实角色在孤注期间确实拒收医疗（守卫依据）")
	_check(bool(_ka.call("_has_empowered_offense")), "孤注期间按强化进攻处理，不躲藏耗时")
	var bomber: Node2D = _enemy(Vector2(130, 104), "enemy_bomber")
	bomber.set("current_hp", 1)
	_check(bool(_ka.call("_can_finish_explosive", bomber)), "孤注免伤可直接斩杀致死自爆虫")
	_k.set("last_stand_left", 0.0)
	_k.set("current_hp", 4.0)
	_build({})
	_check(not bool(_ka.call("_in_last_stand")), "无孤注系列时判定恒为否，旧行为不变")

## 站在道具上却捡不起来（被拒/判定失效）0.6秒后放弃5秒，不再原地打转。
func _test_pickup_contact_guard() -> void:
	await _clear_field()
	_k.call("reset_member")
	_k.position = Vector2(112, 104)
	_k.set("current_hp", 2.0)
	_ka.call("reset_brain")
	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	pickup.set("config", load("res://resources/pickups/pickup_medkit.tres"))
	pickup.position = _k.position + Vector2(3, 0)
	_room.add_child(pickup)
	pickup.process_mode = Node.PROCESS_MODE_DISABLED ## 模拟"拾取永远不成功"的道具
	await physics_frame
	var chosen: int = 0
	var released: bool = false
	for frame: int in range(60):
		_ka.call("_prepare", 1.0 / 60.0)
		if _ka.call("_choose_safe_pickup") != null:
			chosen += 1
		else:
			released = true
			break
		_ka.call("_choose_safe_pickup") ## 同帧重复调用不得重复累计
		await physics_frame
	_check(chosen >= 30 and released, "贴着拾取不成功的道具约0.6秒后放弃（实际 %d 帧）" % chosen)
	_check(_ka.call("_choose_safe_pickup") == null, "放弃期间不再把该道具当目标")
	for frame: int in range(6):
		_ka.call("_prepare", 1.0)
	_check(_ka.call("_choose_safe_pickup") != null, "5秒后重新评估该道具")
	pickup.queue_free()
	await process_frame

## 惊喜IV盒子在场锁枪：同一时间只放一个；扩容到4格也不在同一点连放，换位置才放下一个。
func _test_w_box_policy() -> void:
	await _clear_field()
	var actor: Node2D = _w
	actor.call("reset_member")
	actor.position = Vector2(112, 104)
	_k.position = Vector2(220, 160)
	for offset: Vector2 in [Vector2(40, 0), Vector2(-40, 0), Vector2(0, 40)]:
		var enemy: Node2D = _enemy(actor.position + offset)
		enemy.get_node("ToachDamageArea").set_deferred("monitoring", false)
	for level: int in [4, 1]:
		_build({"w": {"w_surprise": level, "w_capacity": 2, "w_recharge": 2}})
		actor.call("reset_member")
		_wa.call("reset_brain")
		for node: Node in get_nodes_in_group(&"w_time_bomb"):
			node.free()
		_check(int(actor.get("bomb_cells")) == 4, "扩容II后W有4格盒子（惊喜%d）" % level)
		for frame: int in range(150):
			_wa.call("_physics_process", 1.0 / 60.0)
		var boxes: int = get_nodes_in_group(&"w_time_bomb").size()
		_check(boxes == 1, "原地2.5秒只放1个盒子，不叠放（惊喜%d，实际%d）" % [level, boxes])
		actor.position += Vector2(0, -44) ## 离开40px叠放圈
		if level < 4:
			## 惊喜I 的真实生效半径只有 57.6：换位后原三敌（59/59/84px）已经在圈外，
			## 这里补三只真实半径内的敌人，验证"换位置仍能放下一个"，而不是放宽门槛。
			for offset2: Vector2 in [Vector2(30, 0), Vector2(-30, 0), Vector2(0, 30)]:
				var extra_enemy: Node2D = _enemy(actor.position + offset2)
				extra_enemy.get_node("ToachDamageArea").set_deferred("monitoring", false)
		for frame: int in range(90):
			_wa.call("_physics_process", 1.0 / 60.0)
		boxes = get_nodes_in_group(&"w_time_bomb").size()
		if level >= 4:
			_check(boxes == 1, "惊喜IV盒子未爆前不放第二个（避免长时间锁枪，实际%d）" % boxes)
		else:
			_check(boxes == 2, "非锁枪构筑换位置后可再放一个（实际%d）" % boxes)
		actor.position = Vector2(112, 104)
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		node.free()
	_build({})

## W06：正式三人队引爆前必须查全队，不能只看 get_partner() 返回的那一个人。
## 审计路径：W 的 partner 是弑君者，于是允许补枪，真实爆炸把圈内的碎骨盾打掉。
func _test_trio_blast() -> void:
	await _clear_field()
	_build({})
	var actor: Node2D = _w
	actor.call("reset_member")
	actor.position = Vector2(112, 104)
	_k.call("reset_member")
	_k.position = Vector2(240, 104)
	## 第三名队员：真实 SquadActor 加进队伍名册，squad_members() 才看得到它。
	var third: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	third.set_script(load("res://scene/actors/squad_actor.gd"))
	third.set("role_id", "skullshatterer")
	third.set("squad_manager", _room)
	_room.add_child(third)
	third.set_physics_process(false)
	third.set("is_controlled", false)
	(_room.get("members") as Array).append(third)
	var bomber: Node2D = _enemy(Vector2(192, 104), "enemy_bomber")
	bomber.get("config").set("explode_damage", 2.0) ## 固定2伤夹具，不依赖已削弱的正式自爆虫
	bomber.set("current_hp", 1)
	third.position = Vector2(200, 120) ## 距虫 17.9px：在 38px 爆圈内
	await physics_frame
	_wa.get("_support").call("_prepare", 0.0)
	_check(actor.position.distance_to(bomber.position) > 38.0 and _k.position.distance_to(bomber.position) > 38.0,
		"W06 夹具前提：W 与 partner 都在爆圈外（旧逻辑因此放行）")
	_check(not bool(_wa.call("_safe_finishing_shot", bomber, _k)), "W06：第三名队员在爆圈内时 W 拒绝补枪")
	third.position = Vector2(320, 104)
	await physics_frame
	_check(bool(_wa.call("_safe_finishing_shot", bomber, _k)), "W06：全员离开爆圈后恢复允许补枪")
	(_room.get("members") as Array).erase(third)
	third.queue_free()
	bomber.queue_free()
	await process_frame
	await physics_frame

## 极限移速：一帧位移超过停止圈时直接视为到达，不越过再折返（抽搐根源）。
func _test_fast_arrival() -> void:
	await _clear_field()
	_build({"kingslayer": {"ks_sheath": 1}})
	root.get_node("GameState").set("speed_bonus", 0.45)
	_k.call("reset_member")
	_k.position = Vector2(112, 104)
	_k.call("activate_sprint", 6.0)
	_k.set("kill_speed_bonus", 0.5)
	_k.set("kill_speed_left", 2.0)
	_ka.call("reset_brain")
	_ka.call("_prepare", 1.0 / 60.0)
	var step: float = float(_ka.call("_frame_step"))
	var expected: float = float(_k.call("_get_effective_move_spped")) * float(_k.get("sprint_speed_multiplier")) * 1.5 / 60.0
	_check(absf(step - expected) < 0.01 and step > 3.0, "实际帧位移计入黑雾与收刀加速（%.2fpx）" % step)
	var near_goal: Vector2 = _k.position + Vector2(step * 0.9, 0.0)
	_check((_ka.call("_toward", near_goal, 2.0) as Vector2) == Vector2.ZERO, "一帧内可达的目标直接停下，不越点折返")
	var far_goal: Vector2 = _k.position + Vector2(60.0, 0.0)
	_check((_ka.call("_toward", far_goal, 2.0) as Vector2).length() > 0.99, "远处目标仍满速输入，不缓速前进")
	root.get_node("GameState").set("speed_bonus", 0.0)
	_build({})
	_k.call("reset_member")
	_k.set("kill_speed_left", 0.0) ## reset_member 不清收刀加速，这里显式归零
	_ka.call("_prepare", 1.0 / 60.0)
	var normal_step: float = float(_ka.call("_frame_step"))
	_check(normal_step < 2.0, "常速帧位移小于原2px停止圈，旧阈值不变（%.2fpx）" % normal_step)
	_build({})

## 翻滚距离读余势/孤注倍率；绕袭/追猎构筑贴身时主动穿敌翻滚，无对应系列时不触发。
func _test_dodge_builds() -> void:
	await _clear_field()
	_build({"kingslayer": {"ks_raid": 1, "ks_capacity": 1}})
	_k.call("reset_member")
	_k.position = Vector2(112, 104)
	_ka.call("reset_brain")
	_ka.call("_prepare", 1.0 / 60.0)
	_check(is_equal_approx(float(_ka.call("_dodge_distance")), 48.0), "常态翻滚距离48px")
	_k.set("next_dodge_scale", 1.5)
	_check(is_equal_approx(float(_ka.call("_dodge_distance")), 72.0), "余势放大后的翻滚距离按72px检查落点")
	_k.set("next_dodge_scale", 1.0)
	var target: Node2D = _enemy(_k.position + Vector2(20, 0))
	_ka.set("_combat_target", target)
	_check(int(_k.get("dodge_charges")) == 3, "扩容I后弑君者3格储能")
	_check(float(_ka.call("_roll_through_value", target)) >= 1.0, "绕袭未兑现时穿敌翻滚有收益")
	_check(bool(_ka.call("_try_roll_through", target.position - _k.position)) and float(_k.get("dodge_time_left")) > 0.0, "绕袭构筑贴身时主动穿敌翻滚")
	_check(int(_k.get("dodge_charges")) == 2, "穿敌翻滚消耗一格且保留应急储能")
	_k.call("reset_member")
	_k.set("dodge_charges", 1)
	_check(not bool(_ka.call("_try_roll_through", target.position - _k.position)), "只剩一格储能时不为收益翻滚")
	_build({})
	_k.call("reset_member")
	_check(float(_ka.call("_roll_through_value", target)) < 1.0 and not bool(_ka.call("_try_roll_through", target.position - _k.position)), "无绕袭/追猎时不穿敌翻滚（旧行为不变）")
	_build({"kingslayer": {"ks_hunt": 1}})
	_check(float(_ka.call("_roll_through_value", target)) >= 1.0, "追猎：目标还不是猎物时穿敌翻滚有收益")
	_k.call("_mark_prey", target)
	_check(float(_ka.call("_roll_through_value", target)) < 1.0, "已是猎物时不再为标记反复翻滚")
	_k.call("_clear_prey")
	_build({})
	_ka.set("_combat_target", null)

## 防反：斩击窗口内到达的敌弹会被刀光抵消，不再浪费闪避；无防反仍正常闪避。
func _test_deflect_window() -> void:
	await _clear_field()
	for level: int in [1, 0]:
		_build({"kingslayer": {"ks_counter": level}} if level > 0 else {})
		_k.call("reset_member")
		_k.position = Vector2(112, 104)
		_ka.call("reset_brain")
		_ka.call("_prepare", 1.0 / 60.0)
		var bullet: Node2D = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as Node2D
		_room.add_child(bullet)
		bullet.set_physics_process(false)
		bullet.set_process(false)
		bullet.global_position = _k.position + Vector2(-12, 0)
		bullet.set("direction", Vector2.RIGHT)
		bullet.set("speed", 120.0)
		_k.set("_attack_elapsed", 0.1)
		_k.set("_attack_hit", true)
		var dodged: bool = bool(_ka.call("_try_emergency_dodge"))
		if level > 0:
			_check(not dodged, "防反斩击窗口内的来弹不交闪避")
		else:
			_check(dodged, "无防反时迫近来弹仍立即闪避")
		bullet.queue_free()
		await process_frame
	_build({})

## 实战回放：真实地图 × 极端构筑，老问题指标设硬阈值。
func _test_training_episodes() -> void:
	var trainer: Node = (load("res://_tools/diagnostics/squad_build_trainer.gd") as Script).new() as Node
	root.add_child(trainer)
	trainer.call("use_fast_physics", 4.0)
	var cases: Array[Array] = [["floor2_canal", "speed", "w"], ["floor2_foundry", "full", "kingslayer"], ["chapter3_quarry", "kingslayer_hunt", "w"], ["floor1_0", "skull_platform", "w"], ["floor2_canal", "last_stand", "w"], ["floor1_0", "w_box", "kingslayer"]]
	## 诊断：--probe=<地图>/<构筑>/<角色>/<起秒>/<止秒> 时逐帧打印该局该角色的决策现场。
	var probe: PackedStringArray = PackedStringArray()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--probe="):
			probe = argument.trim_prefix("--probe=").split("/")
	for case: Array in cases:
		trainer.set("probe", {"role": probe[2], "from": float(probe[3]), "to": float(probe[4])} if probe.size() == 5 and probe[0] == str(case[0]) and probe[1] == str(case[1]) else {})
		var result: Dictionary = await trainer.call("run_episode", str(case[0]), str(case[1]), str(case[2]), 16.0, 20261017)
		print("SQUAD_BUILDS_EPISODE: " + JSON.stringify(result))
		var members: Dictionary = result["members"] as Dictionary
		for role: String in members.keys():
			var m: Dictionary = members[role] as Dictionary
			var label: String = "%s/%s/%s" % [case[0], case[1], role]
			_check(float(m["flips_per_min"]) <= 30.0, "%s 抽搐反向≤30次/分（%.1f）" % [label, float(m["flips_per_min"])])
			_check(float(m["stall_max"]) <= 1.5, "%s 卡墙最长≤1.5秒（%.2f）" % [label, float(m["stall_max"])])
			_check(float(m["slow_ratio"]) <= 0.05, "%s 远离敌人的缓速输入≤5%%（%.3f）" % [label, float(m["slow_ratio"])])
			_check(int(m["hover"]) <= 1, "%s 原地徘徊窗口≤1（%d）" % [label, int(m["hover"])])
			_check(float(m["pickup_hover_max"]) <= 1.2, "%s 道具上悬停≤1.2秒（%.2f）" % [label, float(m["pickup_hover_max"])])
	trainer.call("use_fast_physics", 1.0)
	await trainer.call("silence_audio")
	trainer.queue_free()
