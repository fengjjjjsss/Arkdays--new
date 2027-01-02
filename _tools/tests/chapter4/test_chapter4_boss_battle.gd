## ===== 七波Boss集成：真实配兵、阶段门控、夺门与共享清场 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等待autoload再创建实际关卡。
func _initialize() -> void:
	_run.call_deferred()

## 每项失败保留准确标签，最终失败退出。
## Let the real title and every intro line complete before inspecting the first Boss.
func _wait_opening(room: Node, battle: Node) -> void:
	var deadline: int = Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline:
		_advance_opening(room)
		var ui: Node = room.get_node("UI")
		var squad: Node = room.get_node("MainlineSquad")
		if not bool(ui.get("level_intro_playing")):
			battle.call("_start_next_wave")
			if int(battle.get("_current_wave_index")) >= 0 and not bool(squad.get("cinematic")) and not room.has_node("CampaignDialogue"):
				return
		await create_timer(0.01, true, false, true).timeout
	_check(false, "actual title and Boss intro complete within six real seconds")

## Advance each actual dialogue line through production callbacks; never forge seen.
func _advance_opening(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 30.0)
	for child: Node in node.get_children():
		_advance_opening(child)

## 真实保存地图冻结物理，只由测试推进有限出兵时钟。
func _fixture() -> Node:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner") as Node
	battle.rules = battle.rules.duplicate(true) as Resource
	battle.rules.max_support_units = 0
	await _wait_opening(room, battle)
	return battle

## 支援入门相同的移除接口清掉测试编队，避免无关掉落与坠毁时钟。
func _empty_units(battle: Node) -> void:
	for unit: Node2D in battle.units.duplicate():
		if is_instance_valid(unit):
			for member: Node2D in unit.alive_members():
				unit.consume_member(member)
	battle._prune_units()

## 结束所有来源，放完死亡动画并解除音频引用。
func _release(battle: Node) -> void:
	battle.get_parent().queue_free()
	await process_frame
	await process_frame

## 单一角色查询不依赖实例名称。
func _boss(battle: Node, role: String) -> Node2D:
	for boss: Node in battle.bosses:
		if is_instance_valid(boss) and boss.get("boss_role") == role and boss.get("is_dead") != true:
			boss.call("finish_arrival")
			return boss as Node2D
	return null

## 波次配兵和阶段屏障实际执行，保留蓝门完全不抢也能通关。
func _waves() -> void:
	var battle: Node = await _fixture()
	_check(battle.bosses.size() == 1 and _boss(battle,"chen") != null, "Chen enters first wave only")
	var total: int = 0
	for wave_index: int in range(7):
		_check(battle._current_wave_index == wave_index, "ordered stage " + str(wave_index+1))
		battle._update_boss_hud()
		var bar: ProgressBar = battle._boss_bar as ProgressBar
		var label: Label = battle._boss_label as Label
		_check(bar.custom_minimum_size == Vector2(320, 8) and label.get_theme_font_size(&"font_size") == 16, "shared previous Boss HUD dimensions and font")
		var expected_name: String = "陈" if wave_index < 3 else "星熊" if wave_index < 6 else "陈 & 星熊"
		_check(label.get_theme_color(&"font_color") == Color(1.0, 1.0, 0.35) and label.text == expected_name, "only the Boss name uses the original title color")
		if wave_index in [2,5]:
			_check(int(battle.bosses[0].get("phase")) == 2, "third/sixth wave forces phase2")
		if wave_index == 3:
			_check(_boss(battle,"chen") == null and _boss(battle,"hoshiguma") != null, "Hoshi replaces defeated Chen")
		if wave_index == 6:
			_check(battle.shared_active and battle.shared_hp == 320.0 and battle.bosses.size() == 2, "final shared HP and both phase2")
		var spawned: int = 0
		var arts_spawned: int = 0
		_check(battle.population_limit() == (24 if wave_index < 6 else 18), "approved ordinary population limit in every wave")
		var seen: Dictionary = {}
		for tick: int in range(40):
			var before: int = battle.live_hostile_count()
			battle._schedule_hostile_batch(0.0 if tick == 0 else 4.01)
			_check(battle.live_hostile_count() <= battle.population_limit(), "population cap includes live ordinary bodies")
			for unit: Node2D in battle.units:
				if unit.team != "enemy" or unit.get("escort_owner") != null or seen.has(unit.get_instance_id()):
					continue
				seen[unit.get_instance_id()] = true
				spawned += unit.alive_members().size()
				arts_spawned += (unit.get("_roster") as Array).count("arts_master")
				var central: bool = not unit.category.ends_with("squad")
				var authored: bool = false
				for gate_id: String in battle.room_waves[wave_index]["seeds"]:
					var seeds: Array = battle.room_waves[wave_index]["seeds"][gate_id]
					var slot: int = seeds.find(unit.get("_seed_value"))
					if slot >= 0:
						authored = unit.get("_roster") == battle.room_waves[wave_index]["rosters"][gate_id][slot]
						_check((gate_id == "Blue5") == central, "formation source gate restriction")
				_check(authored, "fixed roster and seed actually deployed")
				_check(not unit.checkpoint_route.is_empty(), "central and alley units have real checkpoint routes")
				for actor: Node2D in unit.alive_members():
					if actor.get("is_air") == true:
						continue
					var shape: CollisionShape2D = actor.get_node("CollisionShape2D") as CollisionShape2D
					var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
					query.shape = shape.shape
					query.transform = shape.global_transform
					query.collision_mask = 1 | 16
					_check(actor.get_world_2d().direct_space_state.intersect_shape(query,1).is_empty(), "Boss mob body starts clear of walls/platforms")
			if battle._planned.is_empty():
				break
			if before == battle.live_hostile_count():
				_empty_units(battle)
		_check(spawned == int(battle.room_waves[wave_index]["hostile_count"]), "all planned wave bodies spawned")
		_check(arts_spawned == [0, 0, 3, 1, 2, 2, 0][wave_index], "approved A2 count for wave " + str(wave_index + 1))
		total += spawned
		_empty_units(battle)
		if wave_index in [2,5]:
			battle._schedule_hostile_batch(99.0)
			_check(battle._current_wave_index == wave_index and not battle.completed, "Boss death required before next act")
			var boss: Node2D = _boss(battle, "chen" if wave_index == 2 else "hoshiguma")
			boss.set("transition_left", 0.0)
			boss.call("receive_boss_damage", 10000.0, null, &"direct", true)
		if wave_index == 6:
			battle._schedule_hostile_batch(99.0)
			_check(not battle.completed, "all seven ordinary waves insufficient without shared Boss death")
			var chen: Node2D = _boss(battle,"chen")
			var hoshi: Node2D = _boss(battle,"hoshiguma")
			chen.call("receive_boss_damage", 10.0, null, &"direct", true)
			_check(battle.shared_hp == 310.0 and chen.current_hp == 310.0 and hoshi.current_hp == 310.0, "one shared pool hit and both displayed HP sync")
			var hud: CanvasLayer = battle.get("_boss_hud") as CanvasLayer
			var icons: Array = hud.get("_ultimate_icons") as Array
			_check(icons.size() == 2 and icons[0].role == &"chen" and icons[1].role == &"hoshiguma" and hud.find_children("*", "Label", true, false).size() == 1, "sword and shield replace duplicate names on skill meters")
			var trail: ColorRect = bar.get_node("DamageTrail") as ColorRect
			_check(bar.value == 310.0 and trail.visible and is_equal_approx(trail.anchor_left, bar.ratio) and is_equal_approx(trail.anchor_right, 1.0), "damage trail spans only lost HP without delaying the real bar")
			for frame: int in range(40):
				if trail.visible:
					hud.call("_process", 1.0 / 60.0)
			_check(not trail.visible and bar.value == 310.0, "damage trail settles without changing HP")
			battle._spawn_unit("weak_squad_police4", "enemy", Vector2(576, 400))
			hoshi.call("receive_boss_damage", 10000.0, null, &"spell", true)
			_check(chen.is_dead and hoshi.is_dead and battle.final_defeated, "shared zero kills both in same frame")
			var state: Node = root.get_node("GameState")
			var claims: Dictionary = state.get("collectible_boss_claims")
			_check(claims.has("chen_hoshiguma") and claims.has("hoshiguma"), "final shared victory freezes both dedicated rolls")
			_check(not (state.get("collectibles") as Dictionary).has("C073"), "Hoshiguma defeat never directly grants the collectible")
			battle._schedule_hostile_batch(99.0)
			_check(not battle.completed, "final Boss death waits for surviving mobs")
			_empty_units(battle)
			var wreck: Node = Node.new()
			battle.get_parent().add_child(wreck)
			wreck.add_to_group(&"chapter4_vehicle_wreck")
			battle._schedule_hostile_batch(99.0)
			_check(not battle.completed, "final completion waits for falling aircraft")
			wreck.free()
		battle._schedule_hostile_batch(99.0)
	_check(total == 119 and battle.completed and battle.completion_reason == "clear", "seven waves119 actors and untouched-door victory")
	_check(battle.captured_count() == 0, "no capture required to finish full fixed waves")
	await _release(battle)

## 所有门占领不能越过三波屏障；最终入场强制恢复六组门。
func _occupation() -> void:
	var battle: Node = await _fixture()
	var chen: Node2D = _boss(battle,"chen")
	for door: Node2D in battle.doors:
		if door.initial_blue:
			for id: int in range(door.capture_required):
				door.accept_support(800000 + door.get_instance_id() + id)
	for tick: int in range(4):
		battle._schedule_hostile_batch(99.0)
	_check(not battle.completed and battle._current_wave_index == 2, "all six captures cannot bypass Chen act")
	chen.set("transition_left", 0.0)
	chen.call("receive_boss_damage",10000.0,null,&"direct",true)
	battle._schedule_hostile_batch(99.0)
	_check(battle._current_wave_index == 2, "dead Chen surviving guards still require clear")
	_empty_units(battle)
	for tick: int in range(4):
		battle._schedule_hostile_batch(99.0)
	_check(not battle.completed and battle._current_wave_index == 5, "all captures cannot bypass Hoshi act")
	var hoshi: Node2D = _boss(battle,"hoshiguma")
	hoshi.set("transition_left",0.0)
	hoshi.call("receive_boss_damage",10000.0,null,&"direct",true)
	battle._schedule_hostile_batch(99.0)
	_check(battle._current_wave_index == 5, "dead Hoshi surviving guards still require clear")
	_empty_units(battle)
	battle._schedule_hostile_batch(99.0)
	_check(battle._current_wave_index == 6 and battle.captured_count() == 0, "final act restores every complete blue gate")
	_check(battle._planned.size() == 4, "restoration retains all final fixed units")
	await _release(battle)

## 真正进门、延迟还门、取消、额外人数上限和光环结束。
func _skills() -> void:
	var battle: Node = await _fixture()
	var chen: Node2D = _boss(battle,"chen")
	var gate: Node2D = battle._door("Blue0")
	gate.support_progress = 4
	gate.lock_capture(chen, 8.0)
	gate.lock_capture(chen, 3.0)
	_check(gate.accept_support(112233) and gate.support_progress == 4, "locked support leaves but progress stays")
	gate.advance_capture_locks(7.0)
	_check(gate.capture_is_locked(), "repeat lock does not shorten")
	gate.advance_capture_locks(1.1)
	_check(not gate.capture_is_locked() and gate.accept_support(112234) and gate.support_progress == 5, "lock expires and counting resumes")
	gate.captured = true
	_check(battle.boss_restore_gate(chen,3.0,false,0.0), "delayed restore accepted")
	battle._tick_casts(2.99)
	_check(gate.captured, "Chen restore waits3sec")
	battle._tick_casts(0.02)
	_check(not gate.captured and gate.support_progress == 0, "restore resets occupied gate and nextwave only")
	gate.captured = true
	battle.boss_restore_gate(chen,3.0,false,0.0)
	gate.lock_capture(chen,8.0)
	battle.boss_spawn_effect(chen,"dragon")
	battle.boss_cancel_skills(chen)
	battle._tick_casts(4.0)
	_check(gate.captured and not gate.capture_is_locked() and battle._casts.is_empty(), "source cancellation removes cast and lock")
	for effect: Node in get_nodes_in_group(&"chapter4_boss_effect"):
		_check(effect.is_queued_for_deletion(), "source effect immediately canceled")
	gate.captured = false
	_empty_units(battle)
	battle._planned.clear()
	battle.counterattacks.clear()
	_check(battle._queue_lowest(chen,battle._door("Blue5")), "central lowest accepted")
	_check(battle.units[0].template_id == "weak_phalanx_melee6", "central lowest is weak phalanx")
	_check(battle.boss_damage_bonus(battle.units[0].members[0]) == 0.5 and battle.boss_damage_bonus(chen) == 0.0, "Chen aura exempts self")
	var troop: Node2D = battle.units[0].members[0]
	_check(float(troop.call("outgoing_damage_bonus")) == 0.5, "actual ordinary actor gets outgoing bonus")
	battle._queue_lowest(chen,battle._door("Blue0"))
	_check(battle.live_hostile_count() == 10, "small door lowest emits immediately within cap")
	_check(battle.units[1].template_id == "weak_squad_police4", "small door gets squad")
	battle._spawn_unit("weak_phalanx_melee6","enemy",Vector2(576,400))
	battle._spawn_unit("weak_phalanx_melee6","enemy",Vector2(576,400))
	battle._queue_lowest(chen,battle._door("Blue5"))
	_check(not battle._deploy_extra(24) and battle.counterattacks.size() == 1, "full budget queues reinforcement")
	battle.boss_cancel_skills(chen)
	_check(battle.counterattacks.is_empty(), "Boss death cancels queued skill reinforcements")
	chen.call("receive_boss_damage",10000.0,null,&"direct",true)
	_check(float(troop.call("outgoing_damage_bonus")) == 0.0, "death ends aura immediately")
	var squad: Node2D = battle._spawn_unit("weak_squad_police4","enemy",Vector2(72,152),"Blue0")
	gate.captured = true
	battle._goal_for(squad)
	_check(not squad.checkpoints_pending() and squad.tactical_mode in ["clear_gate","recapture"], "squad interrupts alley patrol to retake lost gate")
	var before: int = get_nodes_in_group(&"player").size()
	var support: Node2D = battle._spawn_unit("support_placeholder","support",Vector2(576,400))
	var execution_source: Node2D = Node2D.new()
	battle.get_parent().add_child(execution_source)
	execution_source.global_position = Vector2(576,400)
	var hit_positions: Array[Vector2] = []
	for member: Node2D in support.alive_members():
		hit_positions.append(member.global_position)
	_check(battle.boss_execute_support(execution_source,160.0) and support.alive_members().is_empty(), "execution kills whole chosen support squad")
	var execution_fx: Node2D = null
	for fx: Node in get_nodes_in_group(&"chapter4_boss_skill_fx"):
		if fx.call("belongs_to", execution_source):
			execution_fx = fx as Node2D
	_check(execution_fx != null and execution_fx.get("kind") == &"execution", "actual execution emits source-owned knife lines")
	_check(execution_fx != null and (execution_fx.get("endpoints") as Array).size() == hit_positions.size(), "execution covers each actual soldier without new damage")
	if execution_fx != null:
		for index: int in range(hit_positions.size()):
			_check(execution_fx.to_global(execution_fx.get("endpoints")[index]).is_equal_approx(hit_positions[index]), "execution keeps actual hit position after target death")
	battle.boss_cancel_skills(execution_source)
	_check(execution_fx != null and execution_fx.is_queued_for_deletion(), "controller cancellation also removes nondamaging skill visuals")
	_check(get_nodes_in_group(&"player").size() == before, "execution never removes playable characters")
	await _release(battle)

## 实际物理时钟跑两个二阶段Boss和普通支援，不手动替代武器命中。
func _runtime() -> void:
	var battle: Node = await _fixture()
	_empty_units(battle)
	for boss: Node in battle.bosses.duplicate():
		boss.queue_free()
	battle.bosses.clear()
	await process_frame
	battle._current_wave_index = 6
	battle._load_wave()
	battle._planned.clear()
	battle.rules.max_support_units = 4
	var room: Node2D = battle.get_parent()
	for actor: Node in get_nodes_in_group(&"player"):
		actor.set("dev_invincible",true)
		actor.set_physics_process(false)
		(actor as Node2D).global_position = Vector2(576,400)
	var chen: Node2D = _boss(battle,"chen")
	var hoshi: Node2D = _boss(battle,"hoshiguma")
	chen.set("_skill_left", {"restore":0.0,"secondary":0.0,"effect":0.0})
	hoshi.set("_skill_left", {"restore":0.0,"secondary":0.0,"effect":0.0})
	battle._spawn_unit("support_placeholder","support",Vector2(544,432))
	battle._spawn_unit("weak_squad_police4","enemy",Vector2(592,416),"Blue1")
	battle._door("Blue0").captured = true
	room.process_mode = Node.PROCESS_MODE_INHERIT
	Engine.time_scale = 8.0
	for frame: int in range(150):
		await physics_frame
		_check(battle.live_hostile_count() <= battle.population_limit(), "actual Boss fight ordinary limit")
		if frame == 75:
			chen.set("transition_left",0.0)
			chen.call("receive_boss_damage",10.0,null,&"direct",true)
	Engine.time_scale = 1.0
	room.process_mode = Node.PROCESS_MODE_DISABLED
	_check(not battle.completed and battle.shared_hp == 310.0, "actual combat remains on shared pool")
	_check(not battle._door("Blue0").captured, "actual actor restore skill returns lost gate")
	_check(get_nodes_in_group(&"chapter4_boss_effect").size() <= 2, "actual effect slots bounded")
	await _release(battle)

## 包含实际固定场景的三个独立情景。
func _run() -> void:
	await _waves()
	await _occupation()
	await _skills()
	await _runtime()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("CHAPTER4_BOSS_BATTLE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
