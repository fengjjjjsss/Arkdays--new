## ===== Boss巡逻护卫：五人、低人数四人补充、真实跟随与中央支援 =====
extends "res://_tools/tests/support/test_harness.gd"
## 等待autoload后执行有限房间夹具。
func _initialize() -> void:
	_run.call_deferred()
## 保留精确失败标签。
## 查询实际所属护卫编队。
func _guards(battle: Node, boss: Node) -> Array[Node2D]:
	var result: Array[Node2D] = []
	for unit: Node2D in battle.units:
		if unit.escort_boss() == boss:
			result.append(unit)
	return result
## 静默移除指定数量，使用实际编队减员接口。
func _remove(battle: Node, boss: Node, count: int) -> void:
	var remaining: int = count
	for unit: Node2D in _guards(battle,boss):
		for member: Node2D in unit.alive_members():
			if remaining <= 0:
				return
			unit.consume_member(member)
			remaining -= 1
	battle._prune_units()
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

## 验证阈值、门控制、Boss隔离与非阻塞波次。
func _run() -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = load("res://scene/chapter4/chapter4_boss.tscn").instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner") as Node
	battle.rules = battle.rules.duplicate(true) as Resource
	battle.rules.max_support_units = 0
	await _wait_opening(room, battle)
	var chen: Node2D = battle.bosses[0] as Node2D
	_check(battle._escort_count(chen) == 5, "Chen begins with five actual military police")
	_check(battle.live_hostile_count() == 0, "patrol escort separate from ordinary wave budget")
	var guards: Array[Node2D] = _guards(battle,chen)
	var initial: Node2D = guards[0]
	var melee: int = 0
	var ranged: int = 0
	for member: Node2D in initial.alive_members():
		var id: String = (member.get("actor_data") as Resource).actor_id
		melee += 1 if id == "police_melee" else 0
		ranged += 1 if id == "police_ranged" else 0
	_check(float(initial.get("_march_speed")) == 50.0, "escort speed can catch40px/sec Boss")
	_check(melee == 3 and ranged == 2, "three shield and two ranged military police")
	_check(initial.holds_march_order() and not initial.can_recapture_gate("Blue0"), "escorts retain march instead of splitting to gates")
	_check(not initial.allows_platform(Vector2(576,400)), "ranged guards stay with Boss instead of mounting distant platform")
	chen.global_position = Vector2(100,170)
	_check(battle._goal_for(initial) == chen.global_position, "escort objective follows Boss at current position")
	_remove(battle,chen,3)
	battle._tick_escorts()
	_check(battle._escort_count(chen) == 2, "two guards do not trigger replenishment")
	_remove(battle,chen,1)
	battle._tick_escorts()
	_check(battle._escort_count(chen) == 5, "one guard receives exactly four replacements")
	guards = _guards(battle,chen)
	var reinforcements: Node2D = guards[guards.size()-1]
	_check(reinforcements.get_meta(&"escort_source_gate") == "Blue0", "closest enemy blue gate is real refill origin")
	_check(reinforcements.global_position == battle._door("Blue0").global_position + battle._door("Blue0").spawn_offset, "reinforcements born at door, not teleported to Boss")
	var slots: Array[Vector2] = []
	for unit: Node2D in guards:
		for member: Node2D in unit.alive_members():
			slots.append(member.get("formation_offset"))
	_check(slots.size() == 5, "five live formation slots")
	for index: int in range(slots.size()):
		_check(slots.count(slots[index]) == 1, "survivor and refill slots do not overlap " + str(index))
	for tick: int in range(12):
		battle._tick_escorts()
	_check(battle._escort_count(chen) == 5, "repeated room ticks never duplicate pending/arriving guards")
	_remove(battle,chen,5)
	battle._door("Blue0").captured = true
	battle._tick_escorts()
	guards = _guards(battle,chen)
	_check(battle._escort_count(chen) == 4 and guards[0].get_meta(&"escort_source_gate") == "Blue5", "captured nearest gate excluded; four refill from next closest Blue5")
	_remove(battle,chen,4)
	for door: Chapter4Door in battle.doors:
		if door.initial_blue:
			door.captured = true
	battle._tick_escorts()
	_check(battle._escort_count(chen) == 0, "all blue gates captured prevents hostile refill")
	battle._door("Blue3").restore_enemy_control()
	battle._tick_escorts()
	_check(battle._escort_count(chen) == 4 and _guards(battle,chen)[0].get_meta(&"escort_source_gate") == "Blue3", "retaken gate permits the waiting four-person refill")
	_remove(battle,chen,4)
	chen.set("phase",2)
	battle._tick_escorts()
	_check(battle._escort_count(chen) == 0, "phase two no longer replenishes patrol guards")
	for door: Chapter4Door in battle.doors:
		if door.initial_blue:
			door.restore_enemy_control()
	battle._spawn_boss("hoshiguma",1,false)
	var hoshi: Node2D = battle.bosses[battle.bosses.size()-1] as Node2D
	_check(battle._escort_count(hoshi) == 5 and battle._escort_count(chen) == 0, "Hoshiguma has independent five-person escort")
	battle._spawn_escort(chen,5,Vector2(576,400))
	_check(battle.live_hostile_count() == 0, "two live owners' guards do not consume normal wave budget")
	chen.set("is_dead",true)
	_check(battle.live_hostile_count() == 5, "fallen Boss's surviving guards must now be cleared normally")
	for unit: Node2D in battle.units:
		if unit.escort_owner != null and unit.escort_owner.get_ref() == chen:
			battle._goal_for(unit)
			_check(unit.escort_owner == null and not unit.holds_march_order(), "dead owner releases guards back to ordinary combat")
			_check(float(unit.get("_march_speed")) == 32.0, "fallen owner restores original ordinary police speed")
	var squad: Node2D = battle._spawn_unit("weak_squad_police4","enemy",Vector2(72,152),"Blue0")
	_check(squad.checkpoints_pending(), "alley squad retains authored patrol first")
	squad.checkpoint_index = squad.checkpoint_route.size()
	var target: Vector2 = battle._goal_for(squad)
	_check(squad.tactical_mode == "central_support" and target == Vector2(576,400), "completed alley squad moves to center instead of standing in alley")
	var friend: Node2D = Node2D.new()
	friend.position = Vector2(592,400)
	friend.add_to_group(&"chapter4_support")
	room.add_child(friend)
	_check(battle._goal_for(squad) == friend.global_position, "central support fights central targets")
	friend.queue_free()
	await process_frame
	var following: Node2D = _guards(battle,hoshi)[0]
	following.process_mode = Node.PROCESS_MODE_ALWAYS
	var start: Vector2 = following.center()
	hoshi.global_position += Vector2(80,0)
	following.goal_position = battle._goal_for(following)
	for frame: int in range(180):
		await physics_frame
	_check(following.center().x > start.x + 15.0, "real escort bodies follow displaced patrol owner through physics")
	_check(following.center().distance_to(hoshi.global_position) < start.distance_to(hoshi.global_position), "follow closes actual distance, not only metadata")
	for frame: int in range(220):
		hoshi.global_position += Vector2(0,-float(hoshi.call("_get_speed"))/60.0)
		following.goal_position = battle._goal_for(following)
		await physics_frame
	_check(following.center().distance_to(hoshi.global_position) < 55.0, "guards remain near continuously moving owner dist=%.1f owner_speed=%.1f escort_speed=%.1f" % [following.center().distance_to(hoshi.global_position), float(hoshi.call("_get_speed")), float(following.get("_march_speed"))])
	_check(is_equal_approx(float(hoshi.call("_get_speed")), 30.0), "floor-four Hoshiguma patrols at 30px/sec")
	_check(float(following.get("_march_speed")) >= 50.0, "slow owner keeps escort catch-up speed")
	room.queue_free()
	await process_frame
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	OS.delay_msec(200) ## 等音频mix线程释放真实战斗测试声音。
	await create_timer(0.1).timeout
	print("CHAPTER4_BOSS_ESCORT_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
