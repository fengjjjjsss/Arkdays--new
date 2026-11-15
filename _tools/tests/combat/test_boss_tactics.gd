## ===== 碎骨战术回归：真实地图随机轰炸、转向冲刺与三段派生上限 =====
extends SceneTree

var _room: Node2D ## 真实竞技场及其地板/墙体
var _boss: CharacterBody2D ## 动态加载避免autoload预编译依赖
var _player: Node2D ## 关闭自动输入，用真实受伤函数
var _checks: int = 0 ## 汇总每条实际断言
var _failures: int = 0 ## 失败不打断退出

## 等待autoload后进入真实地图。
func _initialize() -> void:
	call_deferred("_run")

## 覆盖实际地板、伤害、冷却、物理位移及死亡撤销。
func _run() -> void:
	change_scene_to_file("res://scene/floor2/floor2_arena.tscn")
	await process_frame
	await process_frame
	await physics_frame
	await physics_frame
	paused = false
	_room = current_scene as Node2D
	_room.get_node("WaveSpawner").set_process(false)
	_room.get_node("WaveSpawner").set_physics_process(false)
	_player = _room.get_node("Player") as Node2D
	_player.set_physics_process(false)
	_player.set("dev_invincible", true)
	## 房间标题会把角色暂时移出物理空间，等恢复后再手动推进Boss物理帧。
	var hud: Node = _room.get_node("UI")
	if bool(hud.get("level_intro_playing")):
		await Signal(hud, &"level_intro_finished")
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await physics_frame
	_boss = (load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn") as PackedScene).instantiate() as CharacterBody2D
	_room.add_child(_boss)
	_boss.set_physics_process(false)
	await _test_grenades()
	await _test_expanded_damage()
	await _test_cooldowns()
	await _test_spacing()
	await _test_mobile_slash()
	await _test_charge_steering()
	await _test_charge_dynamic_wall()
	await _test_combinations()
	await _test_combo_ready_ranged()
	await _test_death()
	_room.queue_free()
	await process_frame
	## 连同嵌套BGM播放器释放MP3资源，避免快速固定帧率测试退出时资源仍在使用。
	for voice: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(voice as AudioStreamPlayer).stop()
		(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("BOSS_TACTICS_", "PASS" if _failures == 0 else "FAIL", ": checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)

## 断言累计失败，保证测试不会挂在停止的协程。
func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)

## 清理前次真实标记再重置控制状态，避免不同攻击测试互相污染。
func _reset(phase: int = 2) -> void:
	for hazard: Variant in _boss.get("_hazards") as Array:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	(_boss.get("_hazards") as Array).clear()
	for property: String in ["_melee_warning", "_melee_recovery", "_shoot_warning", "_shoot_recovery", "_charge_warning", "_charge_left", "_combo_pause"]:
		_boss.set(property, 0.0)
	_boss.set("_combo_count", 0)
	_boss.set("_boss_phase", phase)
	_boss.set("_boss_speed_multiplier", [1.0, 1.6, 1.85][phase])
	_boss.set("_spacing_retarget_left", 0.0)
	_boss.set("nav_path", PackedVector2Array())
	_boss.call("set_chase_player")
	_boss.set("_attack_cd", 999.0)
	_boss.set("_melee_cd", 999.0)
	_boss.set("_grenade_cd", 999.0)
	_boss.velocity = Vector2.ZERO
	_boss.global_position = Vector2(216, 184)
	_player.global_position = Vector2(312, 184)
	_player.set("current_hp", 3)
	_player.set("is_invincible", false)
	_player.set("shield_cells", 0)
	_player.set("dev_invincible", true)

## 将标记实际位置排序，比较同seed不同玩家位置的地图轰炸。
func _landings() -> Array[Vector2]:
	var result: Array[Vector2] = []
	for hazard: Variant in _boss.get("_hazards") as Array:
		if is_instance_valid(hazard):
			var marker: Node2D = hazard as Node2D
			marker.set_physics_process(false)
			result.append(marker.global_position)
	return result

## 实际墙边第一阶段三点非共线；第三阶段四点分散地板且不跟随玩家。
func _test_grenades() -> void:
	await _reset(0)
	var target: Vector2 = (_room.get_node("N2") as Node2D).global_position
	_boss.call("_fire_grenades", target)
	var first: Array[Vector2] = _landings()
	_expect(first.size() == 3, "真实窄路附近第一阶段仍有三个落点")
	if first.size() == 3:
		_expect(first[0] == target, "第一阶段一枚精确锁玩家起手位置")
		_expect(absf((first[1] - first[0]).cross(first[2] - first[0])) > 100.0, "墙边三枚散射仍不排成直线")
		for point: Vector2 in first:
			_expect(bool(_boss.call("_is_grenade_floor", point)), "第一阶段落点处于真实无墙地板")
	var signatures: Dictionary = {}
	var ground: TileMapLayer = _room.get_node("GroundTileMapLayer") as TileMapLayer
	var centers: Array[Vector2] = [Vector2(312, 184), (_room.get_node("N2") as Node2D).global_position]
	var edge_min: Vector2 = Vector2(INF, INF)
	var edge_max: Vector2 = Vector2(-INF, -INF)
	for cell: Vector2i in ground.get_used_cells():
		var floor_point: Vector2 = ground.to_global(ground.map_to_local(cell))
		if not bool(_boss.call("_is_grenade_floor", floor_point)):
			continue
		if floor_point.x + floor_point.y < edge_min.x + edge_min.y:
			edge_min = floor_point
		if floor_point.x + floor_point.y > edge_max.x + edge_max.y:
			edge_max = floor_point
	centers.append(edge_min)
	centers.append(edge_max)
	_expect(edge_min.is_finite() and edge_max.is_finite(), "实际地图可找到两个最外缘可走地板圆心")
	for center_index: int in range(centers.size()):
		var center: Vector2 = centers[center_index]
		for seed_value: int in range(1, 13):
			await _reset()
			_player.global_position = center
			(_boss.get("_rng") as RandomNumberGenerator).seed = seed_value
			_boss.call("_fire_grenades", center)
			var points: Array[Vector2] = _landings()
			_expect(points.size() == 4, "背水圆心%d%s/seed%d同时四点轰炸" % [center_index, center, seed_value])
			var valid: bool = points.size() == 4
			for index: int in range(points.size()):
				valid = valid and bool(_boss.call("_is_grenade_floor", points[index])) and center.distance_to(points[index]) <= 160.0001
				for previous: int in range(index):
					valid = valid and points[index].distance_to(points[previous]) >= 63.99
				var marker: Node2D = (_boss.get("_hazards") as Array)[index] as Node2D
				valid = valid and is_equal_approx(float(marker.get("blast_radius")), 44.0) and is_equal_approx(float(marker.get("duration")), 1.6)
			_expect(valid, "圆心%d/seed%d四点均在160px内真实地板，间距64/半径44/预警1.6" % [center_index, seed_value])
			var safe_centers: int = 0
			for cell: Vector2i in ground.get_used_cells():
				var floor_point: Vector2 = ground.to_global(ground.map_to_local(cell))
				if not bool(_boss.call("_is_grenade_floor", floor_point)):
					continue
				var outside_all: bool = true
				for landing: Vector2 in points:
					if floor_point.distance_to(landing) <= 44.0:
						outside_all = false
						break
				if outside_all:
					safe_centers += 1
			_expect(safe_centers > 0, "圆心%d/seed%d仍有%d个地板中心位于四个轰炸圆之外" % [center_index, seed_value, safe_centers])
			signatures[str(points)] = true
	_expect(signatures.size() > 1, "不同seed/起手圆心产生不同合法落点")
	await _reset()
	(_boss.get("_rng") as RandomNumberGenerator).seed = 77
	var locked_center: Vector2 = Vector2(200, 168)
	_boss.call("_fire_grenades", locked_center)
	var same_seed: Array[Vector2] = _landings()
	await _reset()
	(_boss.get("_rng") as RandomNumberGenerator).seed = 77
	_player.global_position = Vector2(320, 216)
	_boss.call("_fire_grenades", _player.global_position)
	_expect(_landings() != same_seed, "相同seed改起手圆心后随机轰炸区域随圆心改变")
	await _reset()
	(_boss.get("_rng") as RandomNumberGenerator).seed = 77
	_boss.call("_begin_ranged", locked_center, 0)
	_player.global_position = Vector2(320, 216)
	_boss.call("_physics_process", 0.36)
	var launched: Array[Vector2] = _landings()
	_expect(launched == same_seed, "发射前玩家移动仍沿起手锁定圆心随机取四点")
	_player.global_position = Vector2(248, 296)
	_boss.call("_physics_process", 0.1)
	_expect(_landings() == launched, "预警出生后玩家移动不迁移四个落点")

## 使用真实玩家伤害验证扩大后的圆形和扇形命中边界。
func _test_expanded_damage() -> void:
	for sample: Array in [[40.0, true], [44.1, false]]:
		await _reset()
		_player.set("dev_invincible", false)
		_player.global_position = Vector2(248, 184) + Vector2.RIGHT * float(sample[0])
		_boss.call("_spawn_grenade", Vector2(248, 184))
		var marker: Node2D = (_boss.get("_hazards") as Array).back() as Node2D
		marker.set_physics_process(false)
		marker.call("_detonate")
		_expect(int(_player.get("current_hp")) == (1 if bool(sample[1]) else 3), "背水榴弹%.1fpx真实伤害边界" % float(sample[0]))
	for sample: Array in [[47.9, true], [48.1, false]]:
		await _reset()
		_player.set("dev_invincible", false)
		_player.global_position = _boss.global_position + Vector2.RIGHT * float(sample[0])
		_boss.call("_begin_melee", _player.global_position)
		var marker: Node2D = (_boss.get("_hazards") as Array).back() as Node2D
		marker.set_physics_process(false)
		marker.call("_detonate")
		_expect(int(_player.get("current_hp")) == (1 if bool(sample[1]) else 3), "背水横扫%.1fpx真实伤害边界" % float(sample[0]))
	await _reset()
	_boss.set("_melee_cd", 0.0)
	_expect(bool(_boss.call("_try_begin_melee", _boss.global_position + Vector2.RIGHT * 53.9)), "背水54px内主动近战")
	await _reset()
	_boss.set("_melee_cd", 0.0)
	_expect(not bool(_boss.call("_try_begin_melee", _boss.global_position + Vector2.RIGHT * 54.1)), "背水54px外不启动近战")

## 验证独立榴弹冷却及前后摇仍推进，不被其他技能冷却覆盖。
func _test_cooldowns() -> void:
	for phase: int in range(3):
		await _reset(phase)
		_boss.call("_begin_ranged", _player.global_position, 0)
		var cooldown: float = [2.0, 3.8, 7.0][phase]
		_expect(is_equal_approx(float(_boss.get("_grenade_cd")), cooldown), "阶段%d榴弹独立冷却%.1f秒" % [phase + 1, cooldown])
		var origin: Vector2 = _boss.global_position
		_boss.call("_physics_process", 0.2)
		_expect(_boss.global_position == origin and _boss.velocity == Vector2.ZERO and (_boss.get("_hazards") as Array).is_empty(), "阶段%d仰天开炮蓄力停步且不提前落弹" % (phase + 1))
		_expect(is_equal_approx(float(_boss.get("_grenade_cd")), cooldown - 0.2), "阶段%d前摇也推进榴弹冷却" % (phase + 1))
		_boss.call("_physics_process", 0.16)
		_boss.call("_physics_process", 0.1)
		_expect(is_equal_approx(float(_boss.get("_grenade_cd")), cooldown - 0.46), "阶段%d发射恢复也推进榴弹冷却" % (phase + 1))
		_expect(_boss.global_position == origin and _boss.velocity == Vector2.ZERO, "阶段%d开炮恢复原地停步" % (phase + 1))

## 真实竞技场碰撞移动验证远离、接近、驻留以及转阶段后重新选择战术距离。
func _test_spacing() -> void:
	for phase: int in range(3):
		var band: Vector2 = Vector2(112.0, 144.0) if phase == 0 else Vector2(64.0, 80.0)
		for initial_distance: float in [32.0, 176.0]:
			await _reset(phase)
			_player.global_position = Vector2(312, 184)
			_boss.global_position = _player.global_position - Vector2.RIGHT * initial_distance
			for frame: int in range(480):
				await physics_frame
				_boss.call("_physics_process", 1.0 / 60.0)
			var distance: float = _boss.global_position.distance_to(_player.global_position)
			_expect(distance >= band.x - 1.1 and distance <= band.y + 1.1, "阶段%d由%.0fpx移动至%.2fpx目标距离%s" % [phase + 1, initial_distance, distance, band])
			var origin: Vector2 = _boss.global_position
			for frame: int in range(20):
				await physics_frame
				_boss.call("_physics_process", 1.0 / 60.0)
			_expect(origin.distance_to(_boss.global_position) <= 1.1, "阶段%d达到战术范围后停步避免抖动" % (phase + 1))
	await _reset(0)
	var patrol: Array[Vector2] = [Vector2(184, 184), Vector2(248, 296)]
	_boss.call("set_patrol_points", patrol, 3, true)
	_boss.call("_get_nav_target_position")
	_expect(int(_boss.get("nav_mode")) == 0, "真实波次三圈巡逻在见到玩家后立即进入中距离压制")
	await _reset(0)
	_boss.global_position = Vector2(184, 184)
	_player.global_position = Vector2(312, 184)
	_boss.call("_physics_process", 1.0 / 60.0)
	_expect(_boss.velocity.is_zero_approx(), "首阶段128px中距离驻留")
	_boss.set("current_hp", 100)
	_boss.call("_try_switch_boss_phase")
	for frame: int in range(240):
		await physics_frame
		_boss.call("_physics_process", 1.0 / 60.0)
	var phase_distance: float = _boss.global_position.distance_to(_player.global_position)
	_expect(phase_distance >= 63.0 and phase_distance <= 81.0, "实际血量转阶段后主动接近至4到5身位")

## 蓄力前进与预警同步，固定斩击朝向；伤害结算跟随移动后身体位置。
func _test_mobile_slash() -> void:
	await _reset()
	_player.global_position = _boss.global_position + Vector2(50, 0)
	var origin: Vector2 = _boss.global_position
	_boss.call("_begin_melee", _player.global_position)
	var marker: Node2D = (_boss.get("_hazards") as Array).back() as Node2D
	marker.set_physics_process(false)
	var direction: Vector2 = _boss.get("_melee_direction") as Vector2
	for frame: int in range(12):
		await physics_frame
		_boss.call("_physics_process", 1.0 / 60.0)
	_expect(_boss.global_position.x > origin.x + 4.0, "斩击蓄力通过实际碰撞行走靠近玩家")
	_expect(marker.global_position == _boss.global_position, "移动斩击的扇形预警跟随当前身体")
	_expect((_boss.get("_melee_direction") as Vector2) == direction and is_zero_approx(marker.rotation), "移动蓄力保持起手锁定方向")
	_player.set("dev_invincible", false)
	_player.global_position = _boss.global_position + Vector2(47.9, 0)
	marker.call("_detonate")
	_expect(int(_player.get("current_hp")) == 1, "移动后扇形在当前刀刃位置结算真实伤害")
	_boss.set("_melee_warning", 0.08)
	var strike_origin: Vector2 = _boss.global_position
	await physics_frame
	_boss.call("_physics_process", 1.0 / 60.0)
	_expect(_boss.global_position == strike_origin, "刀刃开始挥动后停步保持命中与动画同步")

## 真正以物理步长执行转弯，验证角速度、最大偏角和有限冲刺距离。
func _test_charge_steering() -> void:
	await _reset(1)
	_boss.global_position = Vector2(200, 184)
	_player.global_position = Vector2(344, 184)
	_expect(bool(_boss.call("_begin_charge", _player.global_position)), "空旷地图冲刺实际起手")
	_boss.call("_physics_process", 0.91)
	_player.global_position = Vector2(360, 280)
	var previous_angle: float = 0.0
	var max_angle: float = 0.0
	var max_turn: float = 0.0
	var distance: float = 0.0
	for frame: int in range(90):
		if float(_boss.get("_charge_left")) <= 0.0:
			break
		var origin: Vector2 = _boss.global_position
		await physics_frame
		_boss.call("_physics_process", 1.0 / 60.0)
		var angle: float = (_boss.get("_charge_direction") as Vector2).angle()
		max_turn = maxf(max_turn, absf(angle_difference(previous_angle, angle)))
		max_angle = maxf(max_angle, absf(angle))
		previous_angle = angle
		distance += origin.distance_to(_boss.global_position)
	_expect(max_angle > deg_to_rad(20.0) and _boss.global_position.y > 194.0, "冲刺朝玩家侧移方向真实弯曲")
	_expect(max_angle <= deg_to_rad(30.0) + 0.00001, "冲刺相对起手方向最多修正30度")
	_expect(max_turn <= deg_to_rad(75.0) / 60.0 + 0.00001, "冲刺每帧角速度最多75度每秒")
	_expect(distance <= 144.01 and float(_boss.get("_charge_left")) == 0.0, "转向冲刺累计路程144px以内并自动结束")
	_expect(_boss.velocity == Vector2.ZERO, "冲刺结束停步进入下一技能窗口")

## 起手之后新增World墙，验证每一步重新扫掠而非只检查初始直线。
func _test_charge_dynamic_wall() -> void:
	await _reset(1)
	_boss.global_position = Vector2(200, 184)
	_player.global_position = Vector2(344, 184)
	_boss.call("_begin_charge", _player.global_position)
	_boss.call("_physics_process", 0.91)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collision: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(4, 80)
	collision.shape = shape
	wall.add_child(collision)
	_room.add_child(wall)
	wall.global_position = Vector2(244, 184)
	await physics_frame
	for frame: int in range(60):
		if float(_boss.get("_charge_left")) <= 0.0:
			break
		await physics_frame
		_boss.call("_physics_process", 1.0 / 60.0)
	_expect(_boss.global_position.x <= 235.1 and _boss.global_position.x > 215.0, "起手后新增墙体仍在身体半径之外阻止冲刺")
	_expect(float(_boss.get("_charge_left")) == 0.0, "撞墙结束冲刺而非卡停保持攻击状态")
	wall.queue_free()
	await physics_frame

## 四种合法派生仍存在；完整第三段后真实计时禁止第四段。
func _test_combinations() -> void:
	var observed: Dictionary = {}
	for previous: String in ["charge", "slash"]:
		for seed_value: int in range(1, 25):
			await _reset()
			_player.global_position = _boss.global_position + Vector2.RIGHT * 40.0
			_boss.set("_combo_count", 1)
			(_boss.get("_rng") as RandomNumberGenerator).seed = seed_value
			var started: bool = bool(_boss.call("_try_combo_followup", previous))
			var next: String = "charge" if float(_boss.get("_charge_warning")) > 0.0 else "slash"
			observed[previous + "->" + next] = true
			_expect(started and int(_boss.get("_combo_count")) == 2, previous + "派生" + next + "计入第二段")
			if observed.has(previous + "->charge") and observed.has(previous + "->slash"):
				break
	_expect(observed.size() == 4, "冲刺和斩击均能派生冲刺或斩击，四个分支真实可达")
	await _reset()
	_player.global_position = _boss.global_position + Vector2.RIGHT * 24.0
	(_boss.get("_rng") as RandomNumberGenerator).seed = 1
	_boss.call("_begin_melee", _player.global_position)
	var max_chain: int = 0
	for frame: int in range(360):
		for marker: Variant in _boss.get("_hazards") as Array:
			if is_instance_valid(marker):
				marker.set_physics_process(false)
		await physics_frame
		(_boss.get("_rng") as RandomNumberGenerator).seed = 1
		_boss.call("_physics_process", 1.0 / 60.0)
		max_chain = maxi(max_chain, int(_boss.get("_combo_count")))
		if float(_boss.get("_combo_pause")) > 0.0:
			break
	_expect(max_chain == 3 and float(_boss.get("_combo_pause")) > 0.0, "真实完整连招恰好三段后进入强制间隔")
	_expect(not bool(_boss.call("_try_combo_followup", "slash")), "三次连击后不能派生第四次")
	_expect(float(_boss.get("_combo_pause")) >= 1.59, "第三次连击之后有1.6秒强制间隔")
	_boss.set("_melee_cd", 0.0)
	_player.global_position = _boss.global_position + Vector2.RIGHT * 24.0
	_expect(not bool(_boss.call("_try_begin_melee", _player.global_position)), "强制间隔近距离不触发第四次横扫")
	_expect(not bool(_boss.call("_begin_charge", _player.global_position + Vector2.RIGHT * 100.0)), "强制间隔不能启动第四次冲刺")
	_boss.call("_physics_process", 1.59)
	_expect(float(_boss.get("_combo_pause")) > 0.0 and float(_boss.get("_melee_warning")) == 0.0 and float(_boss.get("_charge_warning")) == 0.0, "1.59秒时强制间隔仍阻止贴脸第四段")
	_boss.set("_melee_cd", 999.0)
	_boss.call("_physics_process", 0.02)
	_expect(float(_boss.get("_combo_pause")) == 0.0 and int(_boss.get("_combo_count")) == 0, "强制间隔结束才重置连击计数")
	for marker: Variant in _boss.get("_hazards") as Array:
		if is_instance_valid(marker):
			marker.queue_free()
	await process_frame
	(_boss.get("_hazards") as Array).clear()
	_boss.set("_combo_pause", 1.6)
	_boss.call("_begin_ranged", _player.global_position, 1)
	_boss.call("_physics_process", 0.36)
	_expect((_boss.get("_hazards") as Array).size() == 7, "近战强制间隔期间仍能发射扇形枪弹")

## 第三段中同时到期的枪弹/榴弹不能插入连招，技能真正结束后再独立调度。
func _test_combo_ready_ranged() -> void:
	for seed_value: int in [1, 2]:
		await _reset()
		_player.global_position = _boss.global_position + Vector2.RIGHT * 24.0
		(_boss.get("_rng") as RandomNumberGenerator).seed = seed_value
		_boss.call("_begin_melee", _player.global_position)
		for frame: int in range(220):
			for marker: Variant in _boss.get("_hazards") as Array:
				if is_instance_valid(marker):
					marker.set_physics_process(false)
			await physics_frame
			(_boss.get("_rng") as RandomNumberGenerator).seed = 1 if int(_boss.get("_combo_count")) < 2 else seed_value
			_boss.call("_physics_process", 1.0 / 60.0)
			if int(_boss.get("_combo_count")) == 3:
				break
		var kind: String = "slash" if seed_value == 1 else "charge"
		var action_started: bool = float(_boss.get("_melee_warning")) > 0.0 if kind == "slash" else float(_boss.get("_charge_warning")) > 0.0
		_expect(action_started and int(_boss.get("_combo_count")) == 3, "实际第三段%s已起手后测试同时到期射击" % kind)
		_boss.set("_grenade_cd", 0.0)
		_boss.set("_attack_cd", 0.0)
		var ranged_intruded: bool = false
		var count_preserved: bool = true
		for frame: int in range(180):
			for marker: Variant in _boss.get("_hazards") as Array:
				if is_instance_valid(marker):
					marker.set_physics_process(false)
			await physics_frame
			_boss.call("_physics_process", 1.0 / 60.0)
			ranged_intruded = ranged_intruded or float(_boss.get("_shoot_warning")) > 0.0 or float(_boss.get("_shoot_recovery")) > 0.0
			count_preserved = count_preserved and int(_boss.get("_combo_count")) == 3
			if float(_boss.get("_combo_pause")) > 0.0:
				break
		_expect(not ranged_intruded, "第三段%s中两个射击冷却同时到期也不插入射击" % kind)
		_expect(count_preserved, "第三段%s完整过程没有射击重置或第四段增加计数" % kind)
		_expect(float(_boss.get("_combo_pause")) >= 1.59, "第三段%s结束仍进入1.6秒强制间隔" % kind)
		_expect(float(_boss.get("_melee_warning")) == 0.0 and float(_boss.get("_melee_recovery")) == 0.0 and float(_boss.get("_charge_warning")) == 0.0 and float(_boss.get("_charge_left")) == 0.0, "第三段%s结束没有第四段攻击状态" % kind)
		_boss.call("_physics_process", 1.0 / 60.0)
		_expect(float(_boss.get("_shoot_warning")) > 0.0 and int(_boss.get("_shoot_kind")) == 0 and float(_boss.get("_combo_pause")) > 0.0, "第三段%s真正结束后才允许已到期榴弹，强制近战间隔仍生效" % kind)

## 在四处地图预警及连招期间击杀，之后不继续伤害或派生。
func _test_death() -> void:
	await _reset()
	_boss.call("_fire_grenades", _player.global_position)
	var hazards: Array = (_boss.get("_hazards") as Array).duplicate()
	_boss.set("_combo_count", 1)
	_boss.call("_die")
	_player.set("dev_invincible", false)
	for marker: Variant in hazards:
		if is_instance_valid(marker):
			marker.call("_detonate")
	_expect(not bool(_boss.call("_try_combo_followup", "charge")), "碎骨死亡后不再派生连击")
	_expect(int(_player.get("current_hp")) == 3, "四处地图轰炸已排队但死亡后不伤害玩家")
	await process_frame
	var all_freed: bool = true
	for marker: Variant in hazards:
		all_freed = all_freed and not is_instance_valid(marker)
	_expect(all_freed, "死亡撤销四处地图预警")
